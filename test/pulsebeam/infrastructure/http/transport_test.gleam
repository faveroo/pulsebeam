import gleam/int
import gleam/option
import gleam/string
import gleam/time/timestamp
import pulsebeam/infrastructure/clock/system
import pulsebeam/infrastructure/http/transport
import pulsebeam/monitoring/checker
import pulsebeam/monitoring/live
import pulsebeam/service
import pulsebeam/service_check
import support/http_server

fn local_url(status: Int) -> String {
  let assert Ok(port) = http_server.start(status)

  "http://127.0.0.1:" <> int.to_string(port) <> "/"
}

fn run_http_check(
  expected_status: Int,
  response_status: Int,
) -> #(service.Service, service_check.ServiceCheck) {
  let assert Ok(monitored_service) =
    service.new(
      "HTTP Integration Test",
      local_url(response_status),
      expected_status,
      60,
      service.Private,
    )

  #(monitored_service, live.run(monitored_service))
}

pub fn successful_http_check_preserves_result_test() {
  let #(monitored_service, check) = run_http_check(200, 200)

  assert check.service_id == service.id(monitored_service)
  assert check.status == service_check.Up
  assert check.outcome == service_check.HttpResponse(200)

  let assert option.Some(latency) = check.latency_ms
  assert latency >= 0

  let #(seconds, _) =
    check.checked_at
    |> timestamp.to_unix_seconds_and_nanoseconds

  assert seconds > 0
}

pub fn unexpected_http_status_is_down_test() {
  let #(_, check) = run_http_check(404, 200)

  assert check.status == service_check.Down
  assert check.outcome == service_check.HttpResponse(200)
}

pub fn http_503_is_down_but_not_transport_failure_test() {
  let #(_, check) = run_http_check(200, 503)

  assert check.status == service_check.Down
  assert check.outcome == service_check.HttpResponse(503)
}

pub fn connection_failure_preserves_result_test() {
  let assert Ok(monitored_service) =
    service.new("Unavailable", "http://127.0.0.1:1", 200, 60, service.Private)

  let check = live.run(monitored_service)

  assert check.service_id == service.id(monitored_service)
  assert check.status == service_check.Down
  assert check.outcome == service_check.Failure(service_check.ConnectionFailed)
  assert check.latency_ms == option.None

  let #(seconds, _) =
    check.checked_at
    |> timestamp.to_unix_seconds_and_nanoseconds

  assert seconds > 0
}

pub fn transport_returns_http_200_test() {
  let http = transport.new()

  assert http.get(local_url(200)) == Ok(200)
}

pub fn transport_returns_http_503_test() {
  let http = transport.new()

  assert http.get(local_url(503)) == Ok(503)
}

fn custom_check(
  method: String,
  payload: String,
  content_type: String,
  returned: String,
  expected: String,
) -> service_check.ServiceCheck {
  let assert Ok(port) =
    http_server.start_expected(method, payload, content_type, returned)
  let assert Ok(config) =
    service.new(
      "Fixture",
      "http://127.0.0.1:" <> int.to_string(port) <> "/",
      200,
      60,
      service.Private,
    )
  let assert Ok(config) =
    service.with_request(
      config,
      service.RequestConfig(method, payload, content_type, expected, "contains"),
    )
  checker.run(
    config,
    transport.new_with_post_policy(fn(url) { url == service.url(config) }),
    system.new(),
  )
}

pub fn post_sends_payload_and_content_type_test() {
  let check =
    custom_check(
      "POST",
      "{\"ping\":true}",
      "application/json",
      "{\"healthy\":true}",
      "\"healthy\":true",
    )
  assert check.status == service_check.Up
  assert check.outcome == service_check.HttpResponse(200)
}

pub fn get_body_mismatch_is_down_and_preserves_status_test() {
  let check = custom_check("GET", "", "", "broken", "healthy")
  assert check.status == service_check.Down
  assert check.outcome == service_check.HttpContentMismatch(200)
  let assert option.Some(_) = check.latency_ms
}

pub fn head_without_body_test() {
  let check = custom_check("HEAD", "", "", "", "")
  assert check.status == service_check.Up
  assert check.outcome == service_check.HttpResponse(200)
}

pub fn production_transport_denies_loopback_post_even_with_config_test() {
  let assert Ok(config) =
    service.new("Blocked post", "http://127.0.0.1:1/", 200, 60, service.Private)
  let assert Ok(config) =
    service.with_request(
      config,
      service.RequestConfig("POST", "{}", "application/json", "", "contains"),
    )
  let check = live.run(config)
  assert check.status == service_check.Down
  assert check.outcome == service_check.Failure(service_check.InvalidRequest)
}

fn json_check(
  returned: String,
  expected: String,
  expected_code: Int,
) -> service_check.ServiceCheck {
  let assert Ok(port) = http_server.start_expected("GET", "", "", returned)
  let assert Ok(config) =
    service.new(
      "JSON fixture",
      "http://127.0.0.1:" <> int.to_string(port) <> "/",
      expected_code,
      60,
      service.Private,
    )
  let assert Ok(config) =
    service.with_request(
      config,
      service.RequestConfig("GET", "", "", expected, "json_fields"),
    )
  live.run(config)
}

pub fn json_http_checks_match_distinct_failure_reasons_test() {
  let check =
    json_check(
      "{\"healthy\":true,\"details\":{\"id\":1.00}}",
      "{\"details\":{\"id\":1}}",
      200,
    )
  assert check.status == service_check.Up
  assert check.outcome == service_check.HttpResponse(200)

  let malformed = json_check("<html>OK</html>", "{\"healthy\":true}", 200)
  assert malformed.status == service_check.Down
  assert malformed.outcome == service_check.HttpInvalidJson(200)
  let assert option.Some(_) = malformed.latency_ms

  let mismatch = json_check("{\"healthy\":false}", "{\"healthy\":true}", 200)
  assert mismatch.status == service_check.Down
  assert mismatch.outcome == service_check.HttpJsonMismatch(200)
  let assert option.Some(_) = mismatch.latency_ms

  let unavailable = json_check(string.repeat("x", 65_537), "{}", 200)
  assert unavailable.status == service_check.Down
  assert unavailable.outcome == service_check.HttpBodyUnavailable(200)
  let assert option.Some(_) = unavailable.latency_ms
}

pub fn unexpected_http_code_has_priority_over_json_error_test() {
  let check = json_check("<html>not JSON</html>", "{\"healthy\":true}", 201)
  assert check.status == service_check.Down
  assert check.outcome == service_check.HttpResponse(200)
  let assert option.Some(_) = check.latency_ms
}

pub fn non_utf8_json_body_is_unavailable_test() {
  let assert Ok(port) = http_server.start_expected_bits("GET", "", "", <<255>>)
  let assert Ok(config) =
    service.new(
      "Fixture",
      "http://127.0.0.1:" <> int.to_string(port) <> "/",
      200,
      60,
      service.Private,
    )
  let assert Ok(config) =
    service.with_request(
      config,
      service.RequestConfig("GET", "", "", "{}", "json_fields"),
    )
  let check = live.run(config)
  assert check.status == service_check.Down
  assert check.outcome == service_check.HttpBodyUnavailable(200)
  let assert option.Some(_) = check.latency_ms
}
