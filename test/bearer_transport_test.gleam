import gleam/int
import gleam/option.{Some}
import pulsebeam/bearer_token
import pulsebeam/infrastructure/clock/system
import pulsebeam/infrastructure/http/transport
import pulsebeam/monitoring/checker
import pulsebeam/service
import pulsebeam/service_check

@external(erlang, "pulsebeam_tls_fixture_ffi", "start")
fn fixture(token: String) -> Result(Int, Nil)

@external(erlang, "pulsebeam_tls_fixture_ffi", "restore_trust")
fn restore_trust() -> Nil

fn key() -> bearer_token.Key {
  let assert Ok(key) =
    bearer_token.key_from_hex(
      "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",
    )
  key
}

fn service_with_token(url: String, token: String) -> service.Service {
  let assert Ok(config) = service.new("Fixture", url, 200, 60, service.Private)
  let assert Ok(sealed) =
    bearer_token.seal(
      key(),
      service.url(config),
      service.service_id_to_string(service.id(config)),
      token,
    )
  service.with_bearer_token_ciphertext(config, Some(sealed))
}

pub fn authenticated_https_fixture_sends_expected_header_test() {
  let token = "synthetic.test-token"
  let assert Ok(port) = fixture(token)
  let url = "https://localhost:" <> int.to_string(port) <> "/"
  let config = service_with_token(url, token)
  let transport =
    transport.new_with_pinned_fixture(
      fn(_) { False },
      fn(target) { target == url },
      Ok(key()),
      "127.0.0.1",
    )
  let check = checker.run(config, transport, system.new())
  restore_trust()
  assert check.status == service_check.Up
  assert check.outcome == service_check.HttpResponse(200)
}

pub fn token_fails_closed_before_network_with_missing_key_revoked_host_or_tamper_test() {
  // No actual network call can succeed here; :1 is deliberately unavailable.
  let config =
    service_with_token("https://localhost:1/", "synthetic.test-token")
  let forbidden =
    transport.new_with_policies(fn(_) { False }, fn(_) { False }, Ok(key()))
  let no_key =
    transport.new_with_policies(fn(_) { False }, fn(_) { True }, Error(Nil))
  let assert Ok(wrong_key) =
    bearer_token.key_from_hex(
      "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb",
    )
  let wrong =
    transport.new_with_policies(fn(_) { False }, fn(_) { True }, Ok(wrong_key))
  let allowed =
    transport.new_with_policies(fn(_) { False }, fn(_) { True }, Ok(key()))
  let bad = service.with_bearer_token_ciphertext(config, Some("v1:tampered"))
  let outcome = service_check.Failure(service_check.CredentialUnavailable)
  assert checker.run(config, forbidden, system.new()).outcome == outcome
  assert checker.run(config, no_key, system.new()).outcome == outcome
  assert checker.run(config, wrong, system.new()).outcome == outcome
  assert checker.run(bad, allowed, system.new()).outcome == outcome
  // Production constructor never sends to an IP literal or unapproved host.
  assert checker.run(config, transport.new(), system.new()).outcome == outcome
  let plain = service_with_token("http://127.0.0.1:1/", "synthetic.test-token")
  assert checker.run(plain, allowed, system.new()).outcome == outcome
}

pub fn token_never_escapes_to_public_monitor_and_post_opt_in_is_still_required_test() {
  let url = "https://localhost:1/"
  let assert Ok(public) =
    service.new("Public fixture", url, 200, 60, service.Community)
  let assert Ok(sealed) =
    bearer_token.seal(
      key(),
      url,
      service.service_id_to_string(service.id(public)),
      "synthetic.token",
    )
  let public = service.with_bearer_token_ciphertext(public, Some(sealed))
  let transport =
    transport.new_with_policies(fn(_) { False }, fn(_) { True }, Ok(key()))
  assert checker.run(public, transport, system.new()).outcome
    == service_check.Failure(service_check.CredentialUnavailable)
  let private = service_with_token(url, "synthetic.token")
  let assert Ok(post) =
    service.with_request(
      private,
      service.RequestConfig("POST", "{}", "application/json", "", "contains"),
    )
  assert checker.run(post, transport, system.new()).outcome
    == service_check.Failure(service_check.InvalidRequest)
}

pub fn pinned_tls_rejects_wrong_original_hostname_test() {
  let token = "synthetic.test-token"
  let assert Ok(port) = fixture(token)
  let url = "https://wrong-name.invalid:" <> int.to_string(port) <> "/"
  let config = service_with_token(url, token)
  let transport =
    transport.new_with_pinned_fixture(
      fn(_) { False },
      fn(target) { target == url },
      Ok(key()),
      "127.0.0.1",
    )
  let check = checker.run(config, transport, system.new())
  restore_trust()
  assert check.status == service_check.Down
  assert check.outcome == service_check.Failure(service_check.ConnectionFailed)
}
