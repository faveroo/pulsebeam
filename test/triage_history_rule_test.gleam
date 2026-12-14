import gleam/list
import gleam/option.{None}
import gleam/time/timestamp
import pulsebeam/service
import pulsebeam/service_check
import pulsebeam/triage/history_rule as rule

fn config(name) {
  let assert Ok(service) =
    service.new(name, "https://example.invalid", 200, 60, service.Private)
  service
}

fn samples(config, observations: List(#(Int, Int))) {
  list.map(observations, fn(pair) {
    service_check.from_result(
      config,
      timestamp.from_unix_seconds(1000 + pair.0),
      Ok(pair.1),
      None,
    )
  })
}

pub fn equal_snapshots_can_have_separate_onsets_test() {
  let focus = config("checkout")
  let search = config("search")
  let catalog = config("catalog")
  let at = timestamp.from_unix_seconds(1000)
  let now = [#(-120, 200), #(-60, 503), #(0, 503)]
  let old = [#(-360, 200), #(-300, 503), #(0, 503)]
  let ids = [service.id(search), service.id(catalog)]
  let analyze = fn(catalog_history) {
    rule.investigate(service.id(focus), ids, at, fn(id, _, _) {
      case id == service.id(focus), id == service.id(search) {
        True, _ -> Ok(samples(focus, now))
        _, True -> Ok(samples(search, now))
        _, _ -> Ok(samples(catalog, catalog_history))
      }
    })
  }
  let assert Ok(shared) = analyze(now)
  assert shared.action == rule.InspectShared
  assert shared.coincident == ids
  let assert Ok(split) = analyze(old)
  assert split.action == rule.SplitIncidents
  assert split.separate == [service.id(catalog)]
  assert split.coincident == [service.id(search)]
}

pub fn sparse_onsets_are_not_claimed_as_coincident_test() {
  let focus = config("focus")
  let peer = config("peer")
  let assert Ok(report) =
    rule.investigate(
      service.id(focus),
      [service.id(peer)],
      timestamp.from_unix_seconds(1000),
      fn(id, _, _) {
        case id == service.id(focus) {
          True -> Ok(samples(focus, [#(0, 503), #(-60, 200), #(-1, 503)]))
          False -> Ok(samples(peer, [#(-360, 200), #(0, 503)]))
        }
      },
    )
  assert report.action == rule.GetEvidence
  assert report.uncertain == [service.id(peer)]
  assert report.coincident == []
}

pub fn stale_target_does_not_trigger_peer_reads_test() {
  let focus = config("focus")
  let peer = config("peer")
  let assert Ok(report) =
    rule.investigate(
      service.id(focus),
      [service.id(peer)],
      timestamp.from_unix_seconds(1000),
      fn(id, _, _) {
        assert id == service.id(focus)
        Ok(samples(focus, [#(-121, 503)]))
      },
    )
  let assert rule.Stale(_) = report.focus.reading
  assert report.action == rule.GetEvidence
  assert report.peers == []
}

pub fn conflicting_same_timestamp_is_unusable_test() {
  let focus = config("focus")
  let assert Ok(report) =
    rule.investigate(
      service.id(focus),
      [],
      timestamp.from_unix_seconds(1000),
      fn(_, _, _) { Ok(samples(focus, [#(0, 200), #(0, 503)])) },
    )
  assert report.focus.reading == rule.Unavailable(rule.InconsistentSamples)
  assert report.action == rule.GetEvidence
}

pub fn a_transport_failure_counts_as_down_and_recovery_is_visible_test() {
  let focus = config("focus")
  let at = timestamp.from_unix_seconds(1000)
  let failure =
    service_check.from_result(
      focus,
      timestamp.from_unix_seconds(990),
      Error(service_check.Timeout),
      None,
    )
  let assert Ok(report) =
    rule.investigate(service.id(focus), [], at, fn(_, _, _) {
      Ok([failure, ..samples(focus, [#(0, 200)])])
    })
  assert report.action == rule.CheckRecovery
}

pub fn too_many_peers_prevents_all_reads_test() {
  let focus = config("focus")
  let peers =
    list.map(list.repeat(Nil, 6), fn(_) { service.id(config("peer")) })
  assert rule.investigate(
      service.id(focus),
      peers,
      timestamp.from_unix_seconds(1000),
      fn(_, _, _) { panic as "over-budget requests must never read data" },
    )
    == Error(rule.TooManyPeers)
}

pub fn unavailable_or_oversized_history_is_not_treated_as_healthy_test() {
  let focus = config("focus")
  let peer = config("peer")
  let assert Ok(report) =
    rule.investigate(
      service.id(focus),
      [service.id(peer)],
      timestamp.from_unix_seconds(1000),
      fn(id, _, _) {
        case id == service.id(focus) {
          True -> Ok(samples(focus, [#(-120, 200), #(-60, 503), #(0, 503)]))
          False -> Error(rule.TooManySamples)
        }
      },
    )
  assert report.action == rule.GetEvidence
  assert report.peers
    == [rule.Evidence(service.id(peer), rule.Unavailable(rule.TooManySamples))]
}
