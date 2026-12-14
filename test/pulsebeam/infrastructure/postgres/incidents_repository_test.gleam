import gleam/list
import gleam/option.{None, Some}
import gleam/time/timestamp
import pog
import pulsebeam/infrastructure/postgres/incidents_repository as incidents
import pulsebeam/infrastructure/postgres/service_check_repository as checks
import pulsebeam/infrastructure/postgres/service_repository as services
import pulsebeam/repository/persistence_error.{NotFound}
import pulsebeam/service
import pulsebeam/service_check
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

fn create_user(
  database: pog.Connection,
  username: String,
  id: String,
) -> String {
  let assert Ok(_) =
    pog.query(
      "
    INSERT INTO users(id, username, password_hash, role)
    VALUES ($1::uuid, $2, crypt('firm-test-account-01', gen_salt('bf', 4)), 'member')
  ",
    )
    |> pog.parameter(pog.text(id))
    |> pog.parameter(pog.text(username))
    |> pog.execute(database)
  id
}

fn targets(database: pog.Connection) {
  let assert Ok(public) =
    service.new(
      "Public",
      "https://public.example.invalid",
      200,
      60,
      service.Community,
    )
  let assert Ok(private) =
    service.new(
      "Private",
      "https://private.example.invalid",
      200,
      60,
      service.Private,
    )
  let assert Ok(Nil) = services.insert(database, public)
  let assert Ok(Nil) = services.insert(database, private)
  #(public, private)
}

fn add_check(database, config, seconds, status_code) {
  let checked_at = timestamp.from_unix_seconds(seconds)
  let check =
    service_check.from_result(config, checked_at, Ok(status_code), Some(25))
  let assert Ok(Nil) = checks.store(database, check)
  checked_at
}

pub fn repeated_failures_and_recovery_create_one_incident_and_one_alert_per_transition_test() {
  with_rollback(fn(database) {
    let alice =
      create_user(database, "follower", "a3a0c150-8095-416a-a66d-304ee3bf2322")
    let bob =
      create_user(
        database,
        "other_user",
        "b3a0c150-8095-416a-a66d-304ee3bf2322",
      )
    let #(public, private) = targets(database)
    let public_id = service.id(public)
    let private_id = service.id(private)
    assert incidents.favorite(database, alice, private_id) == Error(NotFound)
    assert incidents.favorite(database, alice, public_id) == Ok(Nil)
    assert incidents.favorite(database, alice, public_id) == Ok(Nil)
    assert incidents.favorites(database, alice)
      == Ok([incidents.Favorite(public_id, "Public")])
    assert incidents.favorites(database, bob) == Ok([])

    let _ = add_check(database, public, 100, 200)
    let down = add_check(database, public, 110, 503)
    let _ = add_check(database, public, 120, 503)
    let _ = add_check(database, private, 115, 503)
    let recovered = add_check(database, public, 130, 200)
    let _ = add_check(database, public, 140, 200)
    let assert Ok([incident]) = incidents.public_incidents(database, public_id)
    assert incident.started_at == down
    assert incident.recovered_at == Some(recovered)
    assert incidents.public_incidents(database, private_id) == Ok([])

    let assert Ok([resolution_alert, down_alert]) =
      incidents.alerts(database, alice)
    assert resolution_alert.phase == incidents.Recovered
    assert resolution_alert.incident_id == incident.id
    assert resolution_alert.occurred_at == recovered
    assert resolution_alert.read_at == None
    assert down_alert.phase == incidents.BecameUnavailable
    assert down_alert.occurred_at == down
    assert incidents.alerts(database, bob) == Ok([])
    assert incidents.mark_read(database, bob, down_alert.id) == Error(NotFound)
    assert incidents.mark_read(database, alice, down_alert.id) == Ok(Nil)
    let assert Ok([_, updated]) = incidents.alerts(database, alice)
    let assert Some(first_read) = updated.read_at
    assert incidents.mark_read(database, alice, down_alert.id) == Ok(Nil)
    let assert Ok([_, updated]) = incidents.alerts(database, alice)
    assert updated.read_at == Some(first_read)

    assert incidents.unfavorite(database, alice, public_id) == Ok(Nil)
    let _ = add_check(database, public, 150, 503)
    let assert Ok(alerts) = incidents.alerts(database, alice)
    assert list.length(alerts) == 2
    Nil
  })
}

pub fn late_checks_are_retained_but_cannot_reopen_or_rewrite_incidents_test() {
  with_rollback(fn(database) {
    let user =
      create_user(database, "late_user", "c3a0c150-8095-416a-a66d-304ee3bf2322")
    let #(public, _) = targets(database)
    let id = service.id(public)
    let assert Ok(Nil) = incidents.favorite(database, user, id)
    let down = add_check(database, public, 100, 503)
    let up = add_check(database, public, 120, 200)
    let _ = add_check(database, public, 90, 503)
    let _ = add_check(database, public, 105, 200)
    let assert Ok([incident]) = incidents.public_incidents(database, id)
    assert incident.started_at == down
    assert incident.recovered_at == Some(up)
    let assert Ok([_, _]) = incidents.alerts(database, user)
    let assert Ok([_, _, _, _]) = checks.for_service(database, id)
    Nil
  })
}

pub fn demoted_services_are_hidden_from_all_public_results_and_alerts_test() {
  with_rollback(fn(database) {
    let user =
      create_user(
        database,
        "former_follower",
        "d3a0c150-8095-416a-a66d-304ee3bf2322",
      )
    let #(public, _) = targets(database)
    let id = service.id(public)
    let assert Ok(Nil) = incidents.favorite(database, user, id)
    let _ = add_check(database, public, 100, 503)
    let assert Ok([previous]) = incidents.alerts(database, user)
    let assert Ok(_) =
      pog.query(
        "UPDATE services SET visibility = 'private' WHERE id = $1::uuid",
      )
      |> pog.parameter(pog.text(service.service_id_to_string(id)))
      |> pog.execute(database)
    let _ = add_check(database, public, 120, 200)
    assert incidents.public_incidents(database, id) == Ok([])
    assert incidents.alerts(database, user) == Ok([])
    assert incidents.favorites(database, user) == Ok([])
    assert incidents.mark_read(database, user, previous.id) == Error(NotFound)
    assert incidents.favorite(database, user, id) == Error(NotFound)
    Nil
  })
}
