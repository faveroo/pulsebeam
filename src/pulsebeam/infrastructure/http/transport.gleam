import gleam/bit_array
import gleam/http
import gleam/http/request
import gleam/httpc
import gleam/result
import gleam/string
import pulsebeam/json_fields
import pulsebeam/monitoring/ports
import pulsebeam/private_endpoint
import pulsebeam/service
import pulsebeam/service_check

pub fn new() -> ports.HttpTransport {
  let managed = private_endpoint.configured_hosts("PULSEBEAM_MANAGED_HOSTS")
  let post_hosts = private_endpoint.configured_hosts("PULSEBEAM_POST_HOSTS")
  new_with_post_policy(fn(url) {
    private_endpoint.post_allowed(url, managed, post_hosts)
  })
}

/// Explicit dependency injection for a controlled transport test fixture.
/// Production callers must use new(), which denies POST unless opted in.
pub fn new_with_post_policy(
  post_allowed: fn(String) -> Bool,
) -> ports.HttpTransport {
  ports.HttpTransport(get: get, check: fn(config) {
    case
      service.request_config(config).method == "POST"
      && !post_allowed(service.url(config))
    {
      True -> Error(service_check.InvalidRequest)
      False -> check(config)
    }
  })
}

fn get(url: String) -> Result(Int, service_check.ServiceCheckError) {
  use req <- result.try(
    request.to(url) |> result.map_error(fn(_) { service_check.InvalidRequest }),
  )
  use response <- result.try(send(req))
  Ok(response.status)
}

fn check(
  config: service.Service,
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
  use response <- result.try(send(req))
  let matched = case
    custom.expected_body,
    response.status == service.expected_status(config)
  {
    "", _ | _, False -> service_check.BodyMatched
    expected, True ->
      case bit_array.byte_size(response.body) <= 65_536 {
        False -> service_check.BodyUnavailable
        True ->
          case bit_array.to_string(response.body) {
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
  }
  Ok(#(response.status, matched))
}

fn send(req) {
  case
    httpc.configure()
    |> httpc.follow_redirects(False)
    |> httpc.verify_tls(True)
    |> httpc.dispatch_bits(request.map(req, bit_array.from_string))
  {
    Ok(response) -> Ok(response)
    Error(httpc.ResponseTimeout) -> Error(service_check.Timeout)
    Error(httpc.FailedToConnect(_, _)) -> Error(service_check.ConnectionFailed)
    Error(httpc.InvalidUtf8Response) -> Error(service_check.InvalidResponse)
  }
}
