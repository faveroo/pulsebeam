import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/order.{Eq, Gt, Lt}
import gleam/time/duration
import gleam/time/timestamp.{type Timestamp}
import pulsebeam/service.{type ServiceId}
import pulsebeam/service_check.{type ServiceCheck, Down, ServiceCheck, Up}

const history_seconds = 360

const recent_seconds = 120

const max_onset_seconds = 90

const max_peers = 5

pub type ReadError {
  ReadFailed
  TooManySamples
  InconsistentSamples
}

pub type Reader =
  fn(ServiceId, Timestamp, Timestamp) -> Result(List(ServiceCheck), ReadError)

pub type Action {
  InspectTarget
  InspectShared
  SplitIncidents
  GetEvidence
  CheckRecovery
  NoFailure
}

pub type Onset {
  // Onset is after last_up and no later than first_down.
  Onset(last_up: ServiceCheck, first_down: ServiceCheck)
}

pub type Reading {
  Missing
  Stale(ServiceCheck)
  Unavailable(ReadError)
  Current(
    latest: ServiceCheck,
    onset: Option(Onset),
    earlier_down: Option(ServiceCheck),
  )
}

pub type Evidence {
  Evidence(service_id: ServiceId, reading: Reading)
}

pub type Report {
  Report(
    action: Action,
    focus: Evidence,
    peers: List(Evidence),
    coincident: List(ServiceId),
    separate: List(ServiceId),
    uncertain: List(ServiceId),
    window_start: Timestamp,
    as_of: Timestamp,
  )
}

pub type Error {
  TooManyPeers
}

pub fn investigate(
  focus: ServiceId,
  peers: List(ServiceId),
  as_of: Timestamp,
  read: Reader,
) -> Result(Report, Error) {
  let peers = list.unique(list.filter(peers, fn(peer) { peer != focus }))
  case list.length(peers) > max_peers {
    True -> Error(TooManyPeers)
    False -> {
      let from = timestamp.subtract(as_of, duration.seconds(history_seconds))
      let recent_from =
        timestamp.subtract(as_of, duration.seconds(recent_seconds))
      let focus = read_one(focus, from, recent_from, as_of, read)
      let initial = Report(GetEvidence, focus, [], [], [], [], from, as_of)
      case focus.reading {
        Current(ServiceCheck(status: Up, ..), _, Some(_)) ->
          Ok(Report(..initial, action: CheckRecovery))
        Current(ServiceCheck(status: Up, ..), _, None) ->
          Ok(Report(..initial, action: NoFailure))
        Current(ServiceCheck(status: Down, ..), _, _) -> {
          let evidence =
            list.map(peers, fn(id) {
              read_one(id, from, recent_from, as_of, read)
            })
          Ok(classify(Report(..initial, peers: evidence)))
        }
        _ -> Ok(initial)
      }
    }
  }
}

fn read_one(id, from, recent_from, as_of, read: Reader) -> Evidence {
  let reading = case read(id, from, as_of) {
    Error(error) -> Unavailable(error)
    Ok(rows) -> analyze(rows, id, from, recent_from, as_of)
  }
  Evidence(id, reading)
}

fn analyze(rows: List(ServiceCheck), id, from, recent_from, as_of) -> Reading {
  let valid =
    list.all(rows, fn(row) {
      row.service_id == id
      && timestamp.compare(row.checked_at, from) != Lt
      && timestamp.compare(row.checked_at, as_of) != Gt
    })
  let ordered =
    list.sort(rows, fn(a, b) { timestamp.compare(b.checked_at, a.checked_at) })
  case valid && consistent(ordered) {
    False -> Unavailable(InconsistentSamples)
    True ->
      case ordered {
        [] -> Missing
        [latest, ..older] ->
          case
            timestamp.compare(latest.checked_at, recent_from),
            latest.status
          {
            Lt, _ -> Stale(latest)
            _, Up ->
              Current(
                latest,
                None,
                option.from_result(
                  list.find(older, fn(row) { row.status == Down }),
                ),
              )
            _, Down -> Current(latest, locate_onset(older, latest), None)
          }
      }
  }
}

fn consistent(rows: List(ServiceCheck)) -> Bool {
  case rows {
    [first, second, ..rest] ->
      {
        timestamp.compare(first.checked_at, second.checked_at) != Eq
        || first.status == second.status
      }
      && consistent([second, ..rest])
    _ -> True
  }
}

fn locate_onset(
  older: List(ServiceCheck),
  first_down: ServiceCheck,
) -> Option(Onset) {
  case older {
    [] -> None
    [ServiceCheck(status: Up, ..) as last_up, ..] ->
      Some(Onset(last_up, first_down))
    [older_down, ..rest] -> locate_onset(rest, older_down)
  }
}

fn narrow(onset: Onset) -> Bool {
  let max_end =
    timestamp.add(onset.last_up.checked_at, duration.seconds(max_onset_seconds))
  timestamp.compare(onset.first_down.checked_at, max_end) != Gt
}

type PeerTiming {
  Aligned
  Separate
  Ambiguous
  Healthy
}

fn peer_timing(primary: Onset, evidence: Evidence) -> PeerTiming {
  case evidence.reading {
    Current(ServiceCheck(status: Up, ..), _, _) -> Healthy
    Current(ServiceCheck(status: Down, ..), Some(peer), _) ->
      case
        timestamp.compare(
          peer.first_down.checked_at,
          primary.last_up.checked_at,
        )
        != Gt
        || timestamp.compare(
          primary.first_down.checked_at,
          peer.last_up.checked_at,
        )
        != Gt
      {
        True -> Separate
        False ->
          case narrow(peer) {
            True -> Aligned
            False -> Ambiguous
          }
      }
    _ -> Ambiguous
  }
}

fn classify(report: Report) -> Report {
  case report.focus.reading {
    Current(_, Some(primary), _) -> {
      case narrow(primary) {
        False ->
          Report(
            ..report,
            uncertain: list.map(report.peers, fn(peer) { peer.service_id }),
          )
        True -> {
          let #(aligned, separate, uncertain, healthy) =
            list.fold(report.peers, #([], [], [], []), fn(acc, evidence) {
              let #(aligned, separate, uncertain, healthy) = acc
              let id = evidence.service_id
              case peer_timing(primary, evidence) {
                Aligned -> #([id, ..aligned], separate, uncertain, healthy)
                Separate -> #(aligned, [id, ..separate], uncertain, healthy)
                Ambiguous -> #(aligned, separate, [id, ..uncertain], healthy)
                Healthy -> #(aligned, separate, uncertain, [id, ..healthy])
              }
            })
          let uncertain_down =
            list.any(report.peers, fn(peer) {
              case peer.reading {
                Current(ServiceCheck(status: Down, ..), _, _) ->
                  list.contains(uncertain, peer.service_id)
                _ -> False
              }
            })
          let action = case separate, aligned, healthy, uncertain_down {
            [_, ..], _, _, _ -> SplitIncidents
            _, [_, ..], _, _ -> InspectShared
            _, _, [_, ..], False -> InspectTarget
            _, _, _, _ -> GetEvidence
          }
          Report(
            ..report,
            action:,
            coincident: list.reverse(aligned),
            separate: list.reverse(separate),
            uncertain: list.reverse(uncertain),
          )
        }
      }
    }
    _ ->
      Report(
        ..report,
        uncertain: list.map(report.peers, fn(peer) { peer.service_id }),
      )
  }
}
