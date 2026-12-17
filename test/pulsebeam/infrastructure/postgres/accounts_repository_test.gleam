import envoy
import gleam/dynamic/decode
import gleam/option.{None, Some}
import gleam/string
import pog
import pulsebeam/bearer_token
import pulsebeam/infrastructure/postgres/accounts
import pulsebeam/infrastructure/postgres/private_services
import pulsebeam/infrastructure/postgres/service_repository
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
      bearer_token.KeepToken,
    )
  assert private_services.create_owned(db, owner, settings, [], [])
    == Error(private_services.EndpointNotAllowed)
  let assert Ok(created) =
    private_services.create_owned(db, owner, settings, allowed, [])
  let id = service.id(created)
  assert service.visibility(created) == service.Private
  assert service.is_managed(created)
  let assert Ok(Some(loaded)) = service_repository.find_by_id(db, id)
  assert service.is_managed(loaded)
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
  assert service.is_managed(updated)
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

pub fn bearer_token_storage_rotation_url_binding_and_removal_test() {
  let db = test_postgres.database()
  let assert Ok(owner) = accounts.register(db, username(), password)
  let assert Ok(other) = accounts.register(db, username(), password)
  let previous_key = envoy.get("PULSEBEAM_TOKEN_KEY")
  envoy.unset("PULSEBEAM_TOKEN_KEY")
  let settings =
    private_services.Settings(
      "Bearer owner fixture",
      "https://status.example.com/health",
      200,
      60,
      False,
      service.default_request(),
      bearer_token.ReplaceToken("synthetic.token-a"),
    )
  let allowed = ["status.example.com"]
  assert private_services.create_owned(db, owner, settings, allowed, [])
    == Error(private_services.TokenKeyUnavailable)
  let test_key =
    "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
  envoy.set("PULSEBEAM_TOKEN_KEY", test_key)
  let assert Ok(key) = bearer_token.configured_key()
  let assert Ok(created) =
    private_services.create_owned(db, owner, settings, allowed, [])
  let id = service.id(created)
  let id_string = service.service_id_to_string(id)
  let assert Some(sealed) = service.bearer_token_ciphertext(created)
  assert service.has_bearer_token(created)
  assert !string.contains(sealed, "synthetic.token-a")
  let assert Ok(pog.Returned(rows: [stored], ..)) =
    pog.query(
      "SELECT bearer_token_ciphertext FROM services WHERE id = $1::uuid",
    )
    |> pog.parameter(pog.text(id_string))
    |> pog.returning(decode.at([0], decode.string))
    |> pog.execute(db)
  assert stored == sealed
  assert bearer_token.open(key, settings.url, id_string, stored)
    == Ok("synthetic.token-a")
  assert private_services.find_owned(db, other, id) == Ok(None)
  assert private_services.update_owned(db, other, id, settings, allowed, [])
    == Error(private_services.NotFound)
  let preserve =
    private_services.Settings(
      ..settings,
      name: "Renamed",
      token_action: bearer_token.KeepToken,
    )
  let assert Ok(renamed) =
    private_services.update_owned(db, owner, id, preserve, allowed, [])
  assert service.bearer_token_ciphertext(renamed) == Some(sealed)
  let changed =
    private_services.Settings(..preserve, url: "https://status.example.com/new")
  assert private_services.update_owned(db, owner, id, changed, allowed, [])
    == Error(private_services.TokenTargetChanged)
  assert private_services.find_owned(db, owner, id) == Ok(Some(renamed))
  let rotated =
    private_services.Settings(
      ..changed,
      token_action: bearer_token.ReplaceToken("synthetic.token-b"),
    )
  let assert Ok(new_token) =
    private_services.update_owned(db, owner, id, rotated, allowed, [])
  let assert Some(new_sealed) = service.bearer_token_ciphertext(new_token)
  assert new_sealed != sealed
  assert bearer_token.open(key, rotated.url, id_string, new_sealed)
    == Ok("synthetic.token-b")
  assert bearer_token.open(key, settings.url, id_string, new_sealed)
    == Error(Nil)
  envoy.unset("PULSEBEAM_TOKEN_KEY")
  let remove =
    private_services.Settings(
      ..changed,
      url: settings.url,
      token_action: bearer_token.RemoveToken,
    )
  let assert Ok(removed) =
    private_services.update_owned(db, owner, id, remove, allowed, [])
  assert !service.has_bearer_token(removed)
  case previous_key {
    Ok(value) -> envoy.set("PULSEBEAM_TOKEN_KEY", value)
    Error(_) -> envoy.unset("PULSEBEAM_TOKEN_KEY")
  }
  let assert Ok(_) =
    pog.query("DELETE FROM services WHERE id = $1::uuid")
    |> pog.parameter(pog.text(id_string))
    |> pog.execute(db)
  remove_user(db, owner)
  remove_user(db, other)
}
