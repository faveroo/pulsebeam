import gleam/list
import gleam/option.{None, Some}
import gleam/time/timestamp
import pulsebeam/service
import pulsebeam/service_check
import pulsebeam/triage
import pulsebeam/triage/scripted_model

fn config(name: String) -> service.Service {
  let assert Ok(config) =
    service.new(name, "https://example.invalid", 200, 60, service.Private)
  config
}

pub fn failed_focus_compares_peers_without_asserting_a_root_cause_test() {
  let focus = config("focus")
  let peer = config("peer")
  let other = config("other")
  let at = timestamp.from_unix_seconds(1000)
  let read = fn(id, _, _) {
    let selected = case id == service.id(focus) {
      True -> focus
      False -> peer
    }
    case id == service.id(other) {
      True -> Ok(None)
      False -> Ok(Some(service_check.from_result(selected, at, Ok(503), None)))
    }
  }
  let assert Ok(report) =
    triage.run(
      service.id(focus),
      [service.id(peer), service.id(other)],
      at,
      read,
      scripted_model.decide,
    )
  assert report.finding == triage.FailureAlsoObservedInPeers
  let assert [_, _, triage.Evidence(_, triage.NoSample)] = report.evidence
}

pub fn healthy_peers_do_not_make_a_missing_peer_healthy_test() {
  let focus = config("focus")
  let healthy = config("healthy")
  let missing = config("missing")
  let at = timestamp.from_unix_seconds(1000)
  let read = fn(id, _, _) {
    case id == service.id(focus), id == service.id(healthy) {
      True, _ -> Ok(Some(service_check.from_result(focus, at, Ok(503), None)))
      _, True -> Ok(Some(service_check.from_result(healthy, at, Ok(200), None)))
      _, _ -> Error(Nil)
    }
  }
  let assert Ok(report) =
    triage.run(
      service.id(focus),
      [service.id(healthy), service.id(missing)],
      at,
      read,
      scripted_model.decide,
    )
  assert report.finding == triage.FailureNotObservedInSampledPeers
  let assert [_, _, triage.Evidence(_, triage.Unavailable)] = report.evidence
}

pub fn healthy_focus_does_not_read_peers_test() {
  let focus = config("focus")
  let peer = config("peer")
  let at = timestamp.from_unix_seconds(1000)
  let read = fn(id, _, _) {
    assert id == service.id(focus)
    Ok(Some(service_check.from_result(focus, at, Ok(200), None)))
  }
  let assert Ok(report) =
    triage.run(
      service.id(focus),
      [service.id(peer)],
      at,
      read,
      scripted_model.decide,
    )
  assert report.finding == triage.NoFailureObserved
  assert list.length(report.evidence) == 1
}

pub fn out_of_window_read_cannot_be_used_as_evidence_test() {
  let focus = config("focus")
  let at = timestamp.from_unix_seconds(1000)
  let stale =
    service_check.from_result(
      focus,
      timestamp.from_unix_seconds(879),
      Ok(503),
      None,
    )
  let assert Ok(report) =
    triage.run(
      service.id(focus),
      [],
      at,
      fn(_, _, _) { Ok(Some(stale)) },
      scripted_model.decide,
    )
  assert report.finding == triage.InsufficientEvidence
  assert report.evidence
    == [triage.Evidence(service.id(focus), triage.Unavailable)]
}

pub fn early_finish_or_repeated_tool_call_fails_closed_test() {
  let focus = config("focus")
  let at = timestamp.from_unix_seconds(1000)
  let read = fn(_, _, _) { Ok(None) }
  assert triage.run(service.id(focus), [], at, read, fn(_) { triage.Finish })
    == Error(triage.InvalidDecision)
  assert triage.run(service.id(focus), [], at, read, fn(_) { triage.ReadFocus })
    == Error(triage.InvalidDecision)
}

pub fn peer_budget_is_enforced_before_reading_test() {
  let focus = config("focus")
  let peers =
    list.map(list.repeat(Nil, 6), fn(_) { service.id(config("peer")) })
  let at = timestamp.from_unix_seconds(1000)
  assert triage.run(
      service.id(focus),
      peers,
      at,
      fn(_, _, _) { panic as "must not read" },
      scripted_model.decide,
    )
    == Error(triage.TooManyPeers)
}
