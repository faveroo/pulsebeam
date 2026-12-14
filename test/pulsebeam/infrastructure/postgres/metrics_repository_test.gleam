import gleam/option.{type Option, None, Some}
import gleam/time/duration
import gleam/time/timestamp.{type Timestamp}
import pog
import pulsebeam/infrastructure/postgres/metrics_repository
import pulsebeam/infrastructure/postgres/service_check_repository as checks
import pulsebeam/infrastructure/postgres/service_repository as services
import pulsebeam/service
import pulsebeam/service_check
import pulsebeam/uptime
import support/postgres as test_postgres

fn with_rollback(run: fn(pog.Connection) -> Nil) -> Nil {
  let database = test_postgres.database()
  let assert Error(pog.TransactionRolledBack("rollback-for-test")) =
    pog.transaction(database, fn(transaction) {
      run(transaction)
      Error("rollback-for-test")
    })
  Nil
}

fn add_service(database: pog.Connection, name: String) -> service.Service {
  let assert Ok(config) =
    service.new(name, "https://example.invalid", 200, 60, service.Private)
  let assert Ok(Nil) = services.insert(database, config)
  config
}

fn add_check(
  database: pog.Connection,
  config: service.Service,
  at: Timestamp,
  result: Result(Int, service_check.ServiceCheckError),
  latency: Option(Int),
) -> Nil {
  let check = service_check.from_result(config, at, result, latency)
  let assert Ok(Nil) = checks.store(database, check)
  Nil
}

pub fn periods_filter_by_service_and_include_both_boundaries_test() {
  with_rollback(fn(database) {
    let target = add_service(database, "Metrics target")
    let neighbor = add_service(database, "Not the target")
    let at = timestamp.from_unix_seconds(1_800_000_000)
    let day = timestamp.subtract(at, duration.hours(24))
    let week = timestamp.subtract(at, duration.hours(7 * 24))
    let month = timestamp.subtract(at, duration.hours(30 * 24))
    add_check(
      database,
      target,
      timestamp.subtract(month, duration.seconds(1)),
      Ok(200),
      Some(900),
    )
    add_check(database, target, month, Ok(200), Some(40))
    add_check(database, target, week, Ok(200), Some(60))
    add_check(database, target, day, Ok(200), Some(0))
    add_check(
      database,
      target,
      timestamp.subtract(at, duration.seconds(60)),
      Ok(503),
      Some(200),
    )
    add_check(
      database,
      target,
      timestamp.subtract(at, duration.seconds(30)),
      Error(service_check.Timeout),
      None,
    )
    add_check(database, target, at, Ok(200), None)
    add_check(
      database,
      target,
      timestamp.add(at, duration.seconds(1)),
      Ok(200),
      Some(1000),
    )
    add_check(database, neighbor, at, Ok(200), Some(1000))
    let id = service.id(target)

    let assert Ok(result) =
      metrics_repository.summarize(database, id, uptime.Last24Hours, at)
    assert result.from == day
    assert result.as_of == at
    assert result.total_checks == 4
    assert result.up_checks == 2
    assert result.latency_samples == 2
    assert result.average_latency_ms == Some(100.0)
    assert result.uptime == uptime.Available(50.0)

    let assert Ok(result) =
      metrics_repository.summarize(database, id, uptime.Last7Days, at)
    assert result.from == week
    assert result.total_checks == 5
    assert result.latency_samples == 3
    assert result.average_latency_ms == Some(260.0 /. 3.0)

    let assert Ok(result) =
      metrics_repository.summarize(database, id, uptime.Last30Days, at)
    assert result.from == month
    assert result.total_checks == 6
    assert result.latency_samples == 4
    assert result.average_latency_ms == Some(75.0)
  })
}

pub fn short_history_reports_latency_without_assuming_full_period_uptime_test() {
  with_rollback(fn(database) {
    let target = add_service(database, "Just registered")
    let at = timestamp.from_unix_seconds(1_800_000_000)
    add_check(database, target, at, Ok(200), Some(0))
    let assert Ok(result) =
      metrics_repository.summarize(
        database,
        service.id(target),
        uptime.Last24Hours,
        at,
      )
    assert result.average_latency_ms == Some(0.0)
    assert result.latency_samples == 1
    assert result.uptime == uptime.NotAvailable
  })
}

pub fn no_http_latency_is_unavailable_not_zero_test() {
  with_rollback(fn(database) {
    let target = add_service(database, "Down")
    let at = timestamp.from_unix_seconds(1_800_000_000)
    let id = service.id(target)
    let assert Ok(empty) =
      metrics_repository.summarize(database, id, uptime.Last24Hours, at)
    assert empty.total_checks == 0
    assert empty.average_latency_ms == None
    assert empty.uptime == uptime.NotAvailable
    add_check(
      database,
      target,
      timestamp.subtract(at, duration.hours(48)),
      Ok(200),
      Some(60),
    )
    add_check(database, target, at, Error(service_check.Timeout), None)
    let assert Ok(result) =
      metrics_repository.summarize(database, id, uptime.Last24Hours, at)
    assert result.latency_samples == 0
    assert result.average_latency_ms == None
    assert result.total_checks == 1
    assert result.uptime == uptime.Available(0.0)
  })
}
