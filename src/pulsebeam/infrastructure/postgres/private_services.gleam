import gleam/dynamic/decode
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/string
import pog
import pulsebeam/bearer_token.{
  type TokenAction, KeepToken, RemoveToken, ReplaceToken,
}
import pulsebeam/infrastructure/postgres/accounts
import pulsebeam/private_endpoint
import pulsebeam/service

pub type Settings {
  Settings(
    name: String,
    url: String,
    expected_status: Int,
    interval_seconds: Int,
    enabled: Bool,
    request_config: service.RequestConfig,
    token_action: TokenAction,
  )
}

pub type Error {
  InvalidSettings
  TokenTargetChanged
  TokenKeyUnavailable
  EndpointNotAllowed
  LimitReached
  ActiveLimitReached
  NotFound
  DatabaseFailure
}

const owner_limit = 25

fn service_decoder() -> decode.Decoder(service.Service) {
  use id <- decode.field(0, decode.string)
  use name <- decode.field(1, decode.string)
  use url <- decode.field(2, decode.string)
  use expected <- decode.field(3, decode.int)
  use interval <- decode.field(4, decode.int)
  use enabled <- decode.field(5, decode.bool)
  use method <- decode.field(6, decode.string)
  use payload <- decode.field(7, decode.string)
  use content_type <- decode.field(8, decode.string)
  use expected_body <- decode.field(9, decode.string)
  use expected_body_mode <- decode.field(10, decode.string)
  use sealed <- decode.field(11, decode.optional(decode.string))
  let custom =
    service.RequestConfig(
      method,
      payload,
      content_type,
      expected_body,
      expected_body_mode,
    )
  case service.service_id_from_string(id) {
    Ok(id) ->
      case
        service.reconstitute(
          id,
          name,
          url,
          expected,
          interval,
          enabled,
          service.Private,
        )
        |> result.try(fn(config) { service.with_request(config, custom) })
      {
        Ok(config) ->
          decode.success(
            service.with_bearer_token_ciphertext(config, sealed)
            |> service.with_managed(True),
          )
        Error(_) -> invalid_service()
      }
    Error(_) -> invalid_service()
  }
}

fn invalid_service() -> decode.Decoder(service.Service) {
  let assert Ok(dummy) =
    service.new(
      "invalid persisted service",
      "https://disabled.invalid",
      200,
      60,
      service.Private,
    )
  decode.failure(dummy, "private service")
}

fn validate(
  settings: Settings,
  allowlist: List(String),
  post_hosts: List(String),
) -> Result(Nil, Error) {
  case
    string.byte_size(string.trim(settings.name)) > 0
    && string.byte_size(settings.name) <= 120
    && !string.contains(settings.name, "\u{0000}")
    && settings.expected_status >= 100
    && settings.expected_status <= 599
    && service.valid_request(settings.request_config)
    && valid_token_action(settings.token_action)
    && settings.interval_seconds >= 30
    && settings.interval_seconds <= 86_400
  {
    False -> Error(InvalidSettings)
    True ->
      case
        settings.request_config.method,
        private_endpoint.allowed(string.trim(settings.url), allowlist),
        private_endpoint.post_allowed(
          string.trim(settings.url),
          allowlist,
          post_hosts,
        )
      {
        "POST", _, True -> Ok(Nil)
        "POST", _, False -> Error(EndpointNotAllowed)
        _, True, _ -> Ok(Nil)
        _, False, _ -> Error(EndpointNotAllowed)
      }
  }
}

fn valid_token_action(action: TokenAction) -> Bool {
  case action {
    ReplaceToken(token) -> bearer_token.valid_token(token)
    _ -> True
  }
}

/// Keep is only valid for exactly the target to which ciphertext was bound.
/// Remove never requires the operator key; Replace always requires a valid key.
fn resolve_token(
  id: service.ServiceId,
  previous: Option(service.Service),
  settings: Settings,
) -> Result(Option(String), Error) {
  let target = string.trim(settings.url)
  case settings.token_action {
    RemoveToken -> Ok(None)
    KeepToken ->
      case previous {
        None -> Ok(None)
        Some(old) ->
          case service.bearer_token_ciphertext(old) {
            None -> Ok(None)
            Some(sealed) ->
              case service.url(old) == target {
                True -> Ok(Some(sealed))
                False -> Error(TokenTargetChanged)
              }
          }
      }
    ReplaceToken(token) -> {
      use key <- result.try(
        bearer_token.configured_key()
        |> result.replace_error(TokenKeyUnavailable),
      )
      bearer_token.seal(key, target, service.service_id_to_string(id), token)
      |> result.map(Some)
      |> result.replace_error(TokenKeyUnavailable)
    }
  }
}

fn apply_settings(query: pog.Query(a), settings: Settings) -> pog.Query(a) {
  query
  |> pog.parameter(pog.text(string.trim(settings.name)))
  |> pog.parameter(pog.text(string.trim(settings.url)))
  |> pog.parameter(pog.int(settings.expected_status))
  |> pog.parameter(pog.int(settings.interval_seconds))
  |> pog.parameter(pog.bool(settings.enabled))
  |> pog.parameter(pog.text(settings.request_config.method))
  |> pog.parameter(pog.text(settings.request_config.payload))
  |> pog.parameter(pog.text(settings.request_config.content_type))
  |> pog.parameter(pog.text(settings.request_config.expected_body))
  |> pog.parameter(pog.text(settings.request_config.expected_body_mode))
}

/// A per-owner row lock serializes quota checks across all web workers.
pub fn create_owned(
  db: pog.Connection,
  owner: accounts.User,
  settings: Settings,
  allowlist: List(String),
  post_hosts: List(String),
) -> Result(service.Service, Error) {
  use _ <- result.try(validate(settings, allowlist, post_hosts))
  case
    pog.transaction(db, fn(tx) {
      use _ <- result.try(lock_owner(tx, owner.id))
      use _ <- result.try(check_quota(tx, owner.id))
      use config <- result.try(
        service.new(
          settings.name,
          settings.url,
          settings.expected_status,
          settings.interval_seconds,
          service.Private,
        )
        |> result.replace_error(InvalidSettings),
      )
      let id = service.id(config)
      use sealed <- result.try(resolve_token(id, None, settings))
      case
        pog.query(
          "
      INSERT INTO services (
        id, owner_id, name, url, expected_status, interval_seconds, enabled, visibility, request_method, request_payload, request_content_type, expected_body, expected_body_mode, bearer_token_ciphertext
      )
      VALUES ($12::uuid, $1::uuid, $2, $3, $4, $5, $6, 'private', $7, $8, $9, $10, $11, $13)
      RETURNING id::text, name, url, expected_status, interval_seconds, enabled, request_method, request_payload, request_content_type, expected_body, expected_body_mode, bearer_token_ciphertext
    ",
        )
        |> pog.parameter(pog.text(owner.id))
        |> apply_settings(settings)
        |> pog.parameter(pog.text(service.service_id_to_string(id)))
        |> pog.parameter(pog.nullable(pog.text, sealed))
        |> pog.returning(service_decoder())
        |> pog.execute(tx)
      {
        Ok(pog.Returned(rows: [config], ..)) -> Ok(config)
        Error(pog.ConstraintViolated(_, "pulsebeam_active_service_limit", _)) ->
          Error(ActiveLimitReached)
        _ -> Error(DatabaseFailure)
      }
    })
  {
    Ok(config) -> Ok(config)
    Error(pog.TransactionRolledBack(error)) -> Error(error)
    _ -> Error(DatabaseFailure)
  }
}

fn lock_owner(tx: pog.Connection, id: String) -> Result(Nil, Error) {
  case
    pog.query(
      "SELECT 1 FROM users AS u, LATERAL pg_advisory_xact_lock(hashtextextended(u.id::text, 13)) WHERE u.id = $1::uuid",
    )
    |> pog.parameter(pog.text(id))
    |> pog.returning(decode.at([0], decode.int))
    |> pog.execute(tx)
  {
    Ok(pog.Returned(rows: [1], ..)) -> Ok(Nil)
    Ok(pog.Returned(rows: [], ..)) -> Error(NotFound)
    _ -> Error(DatabaseFailure)
  }
}

fn check_quota(tx: pog.Connection, id: String) -> Result(Nil, Error) {
  case
    pog.query("SELECT count(*) FROM services WHERE owner_id = $1::uuid")
    |> pog.parameter(pog.text(id))
    |> pog.returning(decode.at([0], decode.int))
    |> pog.execute(tx)
  {
    Ok(pog.Returned(rows: [count], ..)) if count < owner_limit -> Ok(Nil)
    Ok(pog.Returned(rows: [_], ..)) -> Error(LimitReached)
    _ -> Error(DatabaseFailure)
  }
}

pub fn update_owned(
  db: pog.Connection,
  owner: accounts.User,
  id: service.ServiceId,
  settings: Settings,
  allowlist: List(String),
  post_hosts: List(String),
) -> Result(service.Service, Error) {
  use _ <- result.try(validate(settings, allowlist, post_hosts))
  case
    pog.transaction(db, fn(tx) {
      use found <- result.try(find_owned_locked(tx, owner, id, True))
      use previous <- result.try(case found {
        Some(config) -> Ok(config)
        None -> Error(NotFound)
      })
      use sealed <- result.try(resolve_token(id, Some(previous), settings))
      case
        pog.query(
          "
      UPDATE services
      SET name = $3, url = $4, expected_status = $5, interval_seconds = $6, enabled = $7, request_method = $8, request_payload = $9, request_content_type = $10, expected_body = $11, expected_body_mode = $12, bearer_token_ciphertext = $13
      WHERE owner_id = $1::uuid AND id = $2::uuid AND visibility = 'private'
      RETURNING id::text, name, url, expected_status, interval_seconds, enabled, request_method, request_payload, request_content_type, expected_body, expected_body_mode, bearer_token_ciphertext
      ",
        )
        |> pog.parameter(pog.text(owner.id))
        |> pog.parameter(pog.text(service.service_id_to_string(id)))
        |> apply_settings(settings)
        |> pog.parameter(pog.nullable(pog.text, sealed))
        |> pog.returning(service_decoder())
        |> pog.execute(tx)
      {
        Ok(pog.Returned(rows: [config], ..)) -> Ok(config)
        Ok(pog.Returned(rows: [], ..)) -> Error(NotFound)
        Error(pog.ConstraintViolated(_, "pulsebeam_active_service_limit", _)) ->
          Error(ActiveLimitReached)
        _ -> Error(DatabaseFailure)
      }
    })
  {
    Ok(config) -> Ok(config)
    Error(pog.TransactionRolledBack(error)) -> Error(error)
    _ -> Error(DatabaseFailure)
  }
}

pub fn find_owned(
  db: pog.Connection,
  owner: accounts.User,
  id: service.ServiceId,
) -> Result(Option(service.Service), Error) {
  find_owned_locked(db, owner, id, False)
}

fn find_owned_locked(
  db: pog.Connection,
  owner: accounts.User,
  id: service.ServiceId,
  lock: Bool,
) -> Result(Option(service.Service), Error) {
  let lock_suffix = case lock {
    True -> " FOR UPDATE"
    False -> ""
  }
  case
    pog.query("
    SELECT id::text, name, url, expected_status, interval_seconds, enabled, request_method, request_payload, request_content_type, expected_body, expected_body_mode, bearer_token_ciphertext
    FROM services WHERE owner_id = $1::uuid AND id = $2::uuid AND visibility = 'private'
  " <> lock_suffix)
    |> pog.parameter(pog.text(owner.id))
    |> pog.parameter(pog.text(service.service_id_to_string(id)))
    |> pog.returning(service_decoder())
    |> pog.execute(db)
  {
    Ok(pog.Returned(rows: [config], ..)) -> Ok(Some(config))
    Ok(pog.Returned(rows: [], ..)) -> Ok(None)
    _ -> Error(DatabaseFailure)
  }
}

pub fn list_owned(
  db: pog.Connection,
  owner: accounts.User,
) -> Result(List(service.Service), Error) {
  case
    pog.query(
      "
    SELECT id::text, name, url, expected_status, interval_seconds, enabled, request_method, request_payload, request_content_type, expected_body, expected_body_mode, bearer_token_ciphertext
    FROM services WHERE owner_id = $1::uuid AND visibility = 'private'
    ORDER BY name, id LIMIT 25
  ",
    )
    |> pog.parameter(pog.text(owner.id))
    |> pog.returning(service_decoder())
    |> pog.execute(db)
  {
    Ok(pog.Returned(rows:, ..)) -> Ok(list.take(rows, owner_limit))
    _ -> Error(DatabaseFailure)
  }
}
