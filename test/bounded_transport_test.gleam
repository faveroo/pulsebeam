import gleam/int
import gleam/option.{None, Some}
import pulsebeam/monitoring/live
import pulsebeam/service
import pulsebeam/service_check

@external(erlang, "pulsebeam_stream_fixture_ffi", "start")
fn fixture(
  mode: String,
  status: Int,
  size: Int,
  delay: Int,
) -> Result(#(Int, Int), Nil)

@external(erlang, "pulsebeam_stream_fixture_ffi", "sent")
fn sent(id: Int) -> Result(Int, Nil)

fn run(
  mode: String,
  status: Int,
  size: Int,
  delay: Int,
  expected: Int,
  method: String,
  assertion: String,
) -> #(service_check.ServiceCheck, Int) {
  let assert Ok(#(port, id)) = fixture(mode, status, size, delay)
  let assert Ok(config) =
    service.new(
      "Bounded HTTP fixture",
      "http://127.0.0.1:" <> int.to_string(port) <> "/",
      expected,
      60,
      service.Private,
    )
  let assert Ok(config) =
    service.with_request(
      config,
      service.RequestConfig(method, "", "", assertion, "contains"),
    )
  #(live.run(config), id)
}

pub fn oversized_fixed_length_status_only_aborts_before_full_transfer_test() {
  let #(check, id) = run("fixed", 200, 4_194_304, 5, 200, "GET", "")
  assert check.status == service_check.Down
  assert check.outcome == service_check.HttpBodyUnavailable(200)
  let assert Some(_) = check.latency_ms
  let assert Ok(bytes) = sent(id)
  assert bytes < 262_144
}

pub fn oversized_non_200_chunked_body_aborts_with_status_test() {
  let #(check, id) = run("chunked", 503, 4_194_304, 2, 503, "GET", "x")
  assert check.status == service_check.Down
  assert check.outcome == service_check.HttpBodyUnavailable(503)
  let assert Some(_) = check.latency_ms
  let assert Ok(bytes) = sent(id)
  assert bytes < 262_144
}

pub fn unexpected_status_precedes_oversized_body_test() {
  let #(check, id) = run("fixed", 503, 4_194_304, 5, 200, "GET", "x")
  assert check.status == service_check.Down
  assert check.outcome == service_check.HttpResponse(503)
  let assert Some(_) = check.latency_ms
  let assert Ok(bytes) = sent(id)
  assert bytes < 262_144
}

pub fn exact_limit_chunked_response_with_trailers_validates_test() {
  let #(check, id) = run("chunked", 200, 65_536, 0, 200, "GET", "xxxxx")
  assert check.status == service_check.Up
  assert check.outcome == service_check.HttpResponse(200)
  assert sent(id) == Ok(65_536)
}

pub fn head_does_not_require_body_despite_large_content_length_test() {
  let #(check, id) = run("head", 200, 4_194_304, 0, 200, "HEAD", "")
  assert check.status == service_check.Up
  assert check.outcome == service_check.HttpResponse(200)
  assert sent(id) == Ok(0)
}

pub fn slow_body_is_unavailable_but_http_status_and_latency_survive_test() {
  let #(check, id) = run("fixed", 200, 8, 4000, 200, "GET", "x")
  assert check.status == service_check.Down
  assert check.outcome == service_check.HttpBodyUnavailable(200)
  let assert Some(ms) = check.latency_ms
  assert ms >= 2500 && ms < 6000
  let assert Ok(_) = sent(id)
}

pub fn slow_header_times_out_before_status_test() {
  let #(check, id) = run("slow_header", 200, 0, 4000, 200, "GET", "")
  assert check.status == service_check.Down
  assert check.outcome == service_check.Failure(service_check.Timeout)
  assert check.latency_ms == None
  let assert Ok(_) = sent(id)
}

pub fn oversized_unterminated_header_closes_connection_test() {
  let #(check, id) = run("oversized_header", 200, 4_194_304, 2, 200, "GET", "")
  assert check.status == service_check.Down
  assert check.outcome == service_check.Failure(service_check.InvalidResponse)
  let assert Ok(bytes) = sent(id)
  assert bytes < 262_144
}

pub fn continuous_drip_is_stopped_by_total_deadline_not_only_idle_timeout_test() {
  let #(check, id) = run("chunked", 200, 65_536, 1000, 200, "GET", "x")
  assert check.status == service_check.Down
  assert check.outcome == service_check.HttpBodyUnavailable(200)
  let assert Some(ms) = check.latency_ms
  assert ms >= 11_000 && ms < 15_000
  let assert Ok(bytes) = sent(id)
  assert bytes < 65_536
}

pub fn response_redirect_is_observed_without_following_test() {
  let #(check, id) = run("redirect", 302, 0, 0, 302, "GET", "")
  assert check.status == service_check.Up
  assert check.outcome == service_check.HttpResponse(302)
  assert sent(id) == Ok(0)
}

@external(erlang, "pulsebeam_stream_fixture_ffi", "owner_death")
fn owner_death() -> Result(Int, Nil)

pub fn killed_monitor_owner_closes_active_response_promptly_test() {
  let assert Ok(elapsed) = owner_death()
  assert elapsed < 1500
}
