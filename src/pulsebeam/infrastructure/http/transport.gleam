import gleam/bit_array
import gleam/http
import gleam/http/request
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/string
import pulsebeam/bearer_token.{type Key}
import pulsebeam/infrastructure/http/egress
import pulsebeam/json_fields
import pulsebeam/monitoring/ports
import pulsebeam/private_endpoint
import pulsebeam/service
import pulsebeam/service_check

pub fn new() -> ports.HttpTransport {
  let managed = private_endpoint.configured_hosts("PULSEBEAM_MANAGED_HOSTS")
  let post_hosts = private_endpoint.configured_hosts("PULSEBEAM_POST_HOSTS")
  new_with_destination_policy(
    fn(url) { private_endpoint.post_allowed(url, managed, post_hosts) },
    fn(url) { private_endpoint.allowed(url, managed) },
    bearer_token.configured_key(),
    fn(config) {
      case
        service.is_managed(config)
        && !private_endpoint.allowed(service.url(config), managed)
      {
        True -> Error(service_check.DestinationDenied)
        False -> Ok(Nil)
      }
    },
    fn(config) {
      case
        service.is_managed(config)
        || service.has_bearer_token(config)
        || service.request_config(config).method == "POST"
      {
        True ->
          egress.resolve(service.url(config))
          |> result.map(Some)
          |> result.replace_error(service_check.DestinationDenied)
        False -> Ok(None)
      }
    },
  )
}

/// Explicit dependency injection for a controlled transport test fixture.
/// Production callers must use new(), which denies POST unless opted in.
/// This legacy fixture constructor always denies authenticated requests.
pub fn new_with_post_policy(
  post_allowed: fn(String) -> Bool,
) -> ports.HttpTransport {
  new_with_policies(post_allowed, fn(_) { False }, Error(Nil))
}

/// Explicit fixture-only policy/key injection; production uses new() above,
/// never this API directly. No production route exposes these policies.
pub fn new_with_policies(
  post_allowed: fn(String) -> Bool,
  token_allowed: fn(String) -> Bool,
  key: Result(Key, Nil),
) -> ports.HttpTransport {
  new_with_destination_policy(
    post_allowed,
    token_allowed,
    key,
    fn(_) { Ok(Nil) },
    fn(_) { Ok(None) },
  )
}

/// Synthetic fixture seam for a pinned IP and original HTTPS authority. The
/// production constructor performs its own allowlist and resolver checks.
pub fn new_with_pinned_fixture(
  post_allowed: fn(String) -> Bool,
  token_allowed: fn(String) -> Bool,
  key: Result(Key, Nil),
  pinned: String,
) -> ports.HttpTransport {
  new_with_destination_policy(
    post_allowed,
    token_allowed,
    key,
    fn(_) { Ok(Nil) },
    fn(_) { Ok(Some(pinned)) },
  )
}

fn new_with_destination_policy(
  post_allowed,
  token_allowed,
  key,
  managed_check,
  destination,
) -> ports.HttpTransport {
  ports.HttpTransport(get: get, check: fn(config) {
    use _ <- result.try(managed_check(config))
    case
      service.request_config(config).method == "POST"
      && !post_allowed(service.url(config))
    {
      True -> Error(service_check.InvalidRequest)
      False -> {
        use authorization <- result.try(authorization_header(
          config,
          token_allowed,
          key,
        ))
        use pinned <- result.try(destination(config))
        check(config, authorization, pinned)
      }
    }
  })
}

fn authorization_header(
  config: service.Service,
  token_allowed: fn(String) -> Bool,
  key: Result(Key, Nil),
) -> Result(Option(String), service_check.ServiceCheckError) {
  case service.bearer_token_ciphertext(config) {
    None -> Ok(None)
    Some(sealed) -> {
      case
        service.visibility(config) == service.Private
        && string.starts_with(service.url(config), "https://")
        && token_allowed(service.url(config)),
        key
      {
        True, Ok(key) ->
          bearer_token.open(
            key,
            service.url(config),
            service.service_id_to_string(service.id(config)),
            sealed,
          )
          |> result.map(fn(token) { Some("Bearer " <> token) })
          |> result.replace_error(service_check.CredentialUnavailable)
        _, _ -> Error(service_check.CredentialUnavailable)
      }
    }
  }
}

fn get(url: String) -> Result(Int, service_check.ServiceCheckError) {
  use req <- result.try(
    request.to(url) |> result.map_error(fn(_) { service_check.InvalidRequest }),
  )
  use #(status, _) <- result.try(send(req, None))
  Ok(status)
}

fn check(
  config: service.Service,
  authorization: Option(String),
  pinned: Option(String),
) -> Result(#(Int, service_check.BodyCheck), service_check.ServiceCheckError) {
  let custom = service.request_config(config)
  use req <- result.try(
    request.to(service.url(config))
    |> result.map_error(fn(_) { service_check.InvalidRequest }),
  )
  let req = case custom.method {
    "POST" ->
      req
      |> request.set_method(http.Post)
      |> request.set_header("content-type", case custom.content_type {
        "" -> "application/octet-stream"
        value -> value
      })
      |> request.set_body(custom.payload)
    "HEAD" -> request.set_method(req, http.Head)
    _ -> req
  }
  let req = case authorization {
    Some(value) -> request.set_header(req, "authorization", value)
    None -> req
  }
  use #(status, body) <- result.try(send(req, pinned))
  let matched = case
    body,
    custom.expected_body,
    status == service.expected_status(config)
  {
    None, _, _ -> service_check.BodyUnavailable
    Some(_), "", _ | Some(_), _, False -> service_check.BodyMatched
    Some(bits), expected, True ->
      case bit_array.to_string(bits) {
        Error(_) -> service_check.BodyUnavailable
        Ok(body) ->
          case custom.expected_body_mode {
            "json_fields" ->
              case json_fields.match_fields(expected, body) {
                json_fields.Matched -> service_check.BodyMatched
                json_fields.InvalidJson -> service_check.BodyInvalidJson
                json_fields.Mismatch -> service_check.BodyJsonMismatch
                json_fields.Unavailable -> service_check.BodyUnavailable
              }
            _ ->
              case string.contains(body, expected) {
                True -> service_check.BodyMatched
                False -> service_check.BodyContentMismatch
              }
          }
      }
  }
  Ok(#(status, matched))
}

fn send(
  req: request.Request(String),
  pinned: Option(String),
) -> Result(#(Int, Option(BitArray)), service_check.ServiceCheckError) {
  let tls = req.scheme == http.Https
  let port = case req.port {
    Some(port) -> port
    None if tls -> 443
    None -> 80
  }
  let path = case req.path {
    "" -> "/"
    path -> path
  }
  let path = case req.query {
    None -> path
    Some(query) -> path <> "?" <> query
  }
  bounded_send(
    pinned,
    req.host,
    port,
    tls,
    http.method_to_string(req.method),
    path,
    #(req.headers, bit_array.from_string(req.body)),
  )
}

@external(erlang, "pulsebeam_bounded_http_ffi", "send")
fn bounded_send(
  pinned: Option(String),
  host: String,
  port: Int,
  tls: Bool,
  method: String,
  path: String,
  contents: #(List(#(String, String)), BitArray),
) -> Result(#(Int, Option(BitArray)), service_check.ServiceCheckError)
