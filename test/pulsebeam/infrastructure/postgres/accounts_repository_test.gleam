import gleam/option.{None, Some}
import gleam/string
import pog
import pulsebeam/infrastructure/postgres/accounts
import pulsebeam/infrastructure/postgres/private_services
import pulsebeam/service
import support/postgres as test_postgres
import youid/uuid

const password = "test-only-strong-password"

fn username() -> String {
  uuid.v7() |> uuid.to_string |> string.replace("-", "")
}

pub fn registration_login_csrf_and_logout_test() {
  let db = test_postgres.database()
  let username = username()
  let assert Ok(user) =
    accounts.register(db, string.uppercase(username), password)
  assert user.username == username
  assert user.role == accounts.Member
  assert accounts.register(db, username, password)
    == Error(accounts.UsernameTaken)
  assert accounts.login(db, username, "invalid-long-password")
    == Error(accounts.InvalidCredentials)
  assert accounts.login(db, "nonexistent", password)
    == Error(accounts.InvalidCredentials)
  let assert Ok(session) = accounts.login(db, username, password)
  let token = accounts.session_token(session)
  let csrf = accounts.session_csrf(session)
  assert token != csrf
  assert accounts.verify_csrf(session, csrf)
  assert !accounts.verify_csrf(session, token)
  assert !accounts.verify_csrf(session, "")
  assert accounts.find_session(db, token) == Ok(Some(session))
  assert accounts.revoke(db, token) == Ok(Nil)
  assert accounts.find_session(db, token) == Ok(None)
  remove_user(db, user)
}

pub fn expired_session_is_not_accepted_test() {
  let db = test_postgres.database()
  let login = username()
  let assert Ok(user) = accounts.register(db, login, password)
  let assert Ok(session) = accounts.login(db, login, password)
  let assert Ok(_) =
    pog.query(
      "UPDATE user_sessions SET expires_at = now() - interval '1 second' WHERE user_id = $1::uuid",
    )
    |> pog.parameter(pog.text(user.id))
    |> pog.execute(db)
  assert accounts.find_session(db, accounts.session_token(session)) == Ok(None)
  remove_user(db, user)
}

pub fn owner_only_access_and_private_visibility_test() {
  let db = test_postgres.database()
  let assert Ok(owner) = accounts.register(db, username(), password)
  let assert Ok(other) = accounts.register(db, username(), password)
  let allowed = ["status.example.com"]
  let settings =
    private_services.Settings(
      "Owner service",
      "https://status.example.com/health",
      200,
      60,
      True,
      service.default_request(),
    )
  assert private_services.create_owned(db, owner, settings, [], [])
    == Error(private_services.EndpointNotAllowed)
  let assert Ok(created) =
    private_services.create_owned(db, owner, settings, allowed, [])
  let id = service.id(created)
  assert service.visibility(created) == service.Private
  assert private_services.find_owned(db, other, id) == Ok(None)
  assert private_services.list_owned(db, other) == Ok([])
  assert private_services.update_owned(db, other, id, settings, allowed, [])
    == Error(private_services.NotFound)
  assert private_services.list_owned(db, owner) == Ok([created])
  let changed =
    private_services.Settings(
      ..settings,
      enabled: False,
      name: "Paused",
      request_config: service.RequestConfig(
        "POST",
        "{}",
        "application/json",
        "{\"healthy\":true}",
        "json_fields",
      ),
    )
  assert private_services.update_owned(db, owner, id, changed, allowed, [])
    == Error(private_services.EndpointNotAllowed)
  let assert Ok(updated) =
    private_services.update_owned(db, owner, id, changed, allowed, allowed)
  assert service.id(updated) == id
  assert service.request_config(updated) == changed.request_config
  assert private_services.find_owned(db, owner, id) == Ok(Some(updated))
  assert private_services.find_owned(db, other, id) == Ok(None)
  assert !service.is_enabled(updated)
  assert private_services.find_owned(db, owner, id) == Ok(Some(updated))
  let assert Ok(_) =
    pog.query("DELETE FROM services WHERE id = $1::uuid")
    |> pog.parameter(pog.text(service.service_id_to_string(id)))
    |> pog.execute(db)
  remove_user(db, owner)
  remove_user(db, other)
}

fn remove_user(db: pog.Connection, user: accounts.User) -> Nil {
  let assert Ok(_) =
    pog.query("DELETE FROM users WHERE id = $1::uuid")
    |> pog.parameter(pog.text(user.id))
    |> pog.execute(db)
  Nil
}
