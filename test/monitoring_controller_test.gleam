import gleam/erlang/process
import gleam/int
import gleam/list
import pog
import pulsebeam/infrastructure/postgres/service_check_repository as checks
import pulsebeam/infrastructure/postgres/service_repository as services
import pulsebeam/monitoring/controller
import pulsebeam/monitoring/runtime
import pulsebeam/repository/persistence_error
import pulsebeam/service
import pulsebeam/service_check
import support/http_server
import support/postgres as test_postgres

fn local_service(name: String, status: Int) -> service.Service {
  let assert Ok(port) = http_server.start_n(status, 2)
  let assert Ok(config) =
    service.new(
      name,
      "http://127.0.0.1:" <> int.to_string(port) <> "/",
      200,
      60,
      service.Private,
    )
  config
}

fn setup(database: pog.Connection) {
  let outcomes = process.new_subject()
  let started = process.new_subject()
  let start = fn(config) {
    let result = runtime.start_live(config, database, outcomes)
    case result {
      Ok(running) -> process.send(started, running)
      Error(_) -> Nil
    }
    result
  }
  #(outcomes, started, start)
}

fn clean(database: pog.Connection, config: service.Service) -> Nil {
  let id = config |> service.id |> service.service_id_to_string
  let assert Ok(_) =
    pog.query("DELETE FROM service_checks WHERE service_id = $1::uuid")
    |> pog.parameter(pog.text(id))
    |> pog.execute(database)
  let assert Ok(_) =
    pog.query("DELETE FROM services WHERE id = $1::uuid")
    |> pog.parameter(pog.text(id))
    |> pog.execute(database)
  Nil
}

fn wait_for_exit(pid: process.Pid) -> Nil {
  let monitor = process.monitor(pid)
  let selector =
    process.new_selector()
    |> process.select_specific_monitor(monitor, fn(_) { Nil })
  let assert Ok(Nil) = process.selector_receive(selector, within: 1000)
  Nil
}

pub fn changes_and_restart_preserve_persisted_history_test() {
  let database = test_postgres.database()
  let config = local_service("Lifecycle", 200)
  let id = service.id(config)
  let assert Ok(Nil) = services.insert(database, config)
  let load = fn() {
    case services.monitoring_snapshot(database) {
      Ok(snapshot) ->
        Ok(
          list.filter(snapshot.services, fn(config) { service.id(config) == id }),
        )
      Error(error) -> Error(error)
    }
  }
  let #(outcomes, started, start) = setup(database)
  let assert #(state, [controller.Started(first_id)]) =
    controller.tick(controller.new(), load, start)
  assert first_id == id
  let assert Ok(Ok(Nil)) = process.receive(outcomes, within: 2000)
  let assert Ok(first) = process.receive(started, within: 1000)
  let assert Ok([original]) = checks.for_service(database, id)

  // A failed database read must not stop the healthy pipeline.
  let #(state, failed) =
    controller.tick(
      state,
      fn() { Error(persistence_error.ConnectionFailed) },
      start,
    )
  assert failed == [controller.LoadFailed(persistence_error.ConnectionFailed)]
  let assert Ok(first_pids) = runtime.process_ids(first)
  assert list.all(first_pids, process.is_alive)

  let assert Ok(Nil) = services.update(database, service.disable(config))
  let #(state, events) = controller.tick(state, load, start)
  assert events == [controller.Stopped(id)]
  list.each(first_pids, wait_for_exit)
  let assert #(state, []) = controller.tick(state, load, start)
  assert checks.for_service(database, id) == Ok([original])
  controller.stop(state)

  // Reloading from the database respects disabled status and original ID.
  let assert #(state, []) = controller.tick(controller.new(), load, start)
  let assert Ok(Nil) = services.update(database, service.enable(config))
  let #(state, resumed) = controller.tick(state, load, start)
  assert resumed == [controller.Started(id)]
  let assert Ok(Ok(Nil)) = process.receive(outcomes, within: 2000)
  let assert Ok([new, previous]) = checks.for_service(database, id)
  assert previous == original
  assert new.service_id == id
  assert new.status == service_check.Up
  controller.stop(state)
  clean(database, config)
}

pub fn failed_pipeline_is_replaced_without_restarting_other_services_test() {
  let database = test_postgres.database()
  let healthy = local_service("Healthy neighbor", 200)
  let unhealthy = local_service("Failed component", 503)
  let healthy_id = service.id(healthy)
  let unhealthy_id = service.id(unhealthy)
  let assert Ok(Nil) = services.insert(database, healthy)
  let assert Ok(Nil) = services.insert(database, unhealthy)
  let load = fn() { Ok([healthy, unhealthy]) }
  let #(outcomes, started, start) = setup(database)
  let #(state, events) = controller.tick(controller.new(), load, start)
  assert list.contains(events, controller.Started(healthy_id))
  assert list.contains(events, controller.Started(unhealthy_id))
  let assert Ok(first) = process.receive(started, within: 1000)
  let assert Ok(second) = process.receive(started, within: 1000)
  let #(good, bad) = case runtime.service_id(first) == healthy_id {
    True -> #(first, second)
    False -> #(second, first)
  }
  let assert Ok(Ok(Nil)) = process.receive(outcomes, within: 2000)
  let assert Ok(Ok(Nil)) = process.receive(outcomes, within: 2000)
  let assert Ok([neighbor_history]) = checks.for_service(database, healthy_id)
  let assert Ok([prior_failure]) = checks.for_service(database, unhealthy_id)
  assert prior_failure.outcome == service_check.HttpResponse(503)
  let assert Ok(good_pids) = runtime.process_ids(good)
  let assert Ok([_, failed_worker, ..] as bad_pids) = runtime.process_ids(bad)
  process.kill(failed_worker)
  wait_for_exit(failed_worker)

  let #(state, events) = controller.tick(state, load, start)
  assert list.contains(events, controller.Failed(unhealthy_id))
  list.each(bad_pids, wait_for_exit)
  let #(state, more_events) = controller.tick(state, load, start)
  let recovered = list.append(events, more_events)
  assert list.contains(recovered, controller.Started(unhealthy_id))
  assert !list.contains(recovered, controller.Started(healthy_id))
  assert list.all(good_pids, process.is_alive)
  let assert Ok(replacement) = process.receive(started, within: 1000)
  assert runtime.service_id(replacement) == unhealthy_id
  let assert Ok(new_pids) = runtime.process_ids(replacement)
  assert !list.any(new_pids, fn(pid) { list.contains(bad_pids, pid) })
  let assert Ok(Ok(Nil)) = process.receive(outcomes, within: 2000)
  let assert Ok([latest, previous]) = checks.for_service(database, unhealthy_id)
  assert latest.outcome == service_check.HttpResponse(503)
  assert previous == prior_failure
  assert checks.for_service(database, healthy_id) == Ok([neighbor_history])

  controller.stop(state)
  clean(database, healthy)
  clean(database, unhealthy)
}

pub fn malformed_row_does_not_hide_valid_services_test() {
  let database = test_postgres.database()
  let valid = local_service("Valid", 200)
  let invalid = local_service("Malformed", 200)
  let invalid_id = invalid |> service.id |> service.service_id_to_string
  let assert Ok(Nil) = services.insert(database, valid)
  let assert Ok(Nil) = services.insert(database, invalid)
  let assert Ok(_) =
    pog.query("UPDATE services SET url = 'invalid' WHERE id = $1::uuid")
    |> pog.parameter(pog.text(invalid_id))
    |> pog.execute(database)
  let assert Ok(snapshot) = services.monitoring_snapshot(database)
  assert list.contains(snapshot.services, valid)
  assert !list.any(snapshot.services, fn(config) {
    service.id(config) == service.id(invalid)
  })
  assert snapshot.invalid_rows >= 1
  clean(database, valid)
  clean(database, invalid)
}
