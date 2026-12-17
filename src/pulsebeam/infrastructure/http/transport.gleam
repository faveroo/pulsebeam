import gleam/bit_array
import gleam/http
import gleam/http/request
import gleam/httpc
import gleam/result
import gleam/string
import pulsebeam/monitoring/ports
import pulsebeam/service
import pulsebeam/service_check

pub fn new() -> ports.HttpTransport {
  ports.HttpTransport(get: get, check: check)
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
) -> Result(#(Int, Bool), service_check.ServiceCheckError) {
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
  let matched = case custom.expected_body {
    "" -> True
    expected ->
      case
        bit_array.byte_size(response.body) <= 65_536,
        bit_array.to_string(response.body)
      {
        True, Ok(body) -> string.contains(body, expected)
        _, _ -> False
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
