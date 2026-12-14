import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/order
import gleam/time/duration
import gleam/time/timestamp.{type Timestamp}
import pulsebeam/service.{type ServiceId}
import pulsebeam/service_check.{type ServiceCheck, Down, ServiceCheck, Up}

pub type Decision {
  ReadFocus
  ReadPeers
  Finish
}

pub type Reading {
  Observed(ServiceCheck)
  NoSample
  Unavailable
}

pub type Evidence {
  Evidence(service_id: ServiceId, reading: Reading)
}

pub type Context {
  Context(
    focus: Option(Evidence),
    peers: Option(List(Evidence)),
    available_peers: Int,
  )
}

pub type Finding {
  NoFailureObserved
  InsufficientEvidence
  FailureWithoutPeerEvidence
  FailureAlsoObservedInPeers
  FailureNotObservedInSampledPeers
}

pub type Report {
  Report(
    finding: Finding,
    evidence: List(Evidence),
    window_start: Timestamp,
    as_of: Timestamp,
  )
}

pub type RunError {
  InvalidDecision
  TooManyPeers
}

pub type Reader =
  fn(ServiceId, Timestamp, Timestamp) -> Result(Option(ServiceCheck), Nil)

const max_peers = 5

/// The caller selects the permitted service IDs. The model can only choose
/// which of the named read operations to run and when to finish. Every
/// accepted decision consumes a previously unused step, bounding the loop.
pub fn run(
  focus: ServiceId,
  peers: List(ServiceId),
  as_of: Timestamp,
  read: Reader,
  decide: fn(Context) -> Decision,
) -> Result(Report, RunError) {
  let peers = list.unique(list.filter(peers, fn(peer) { peer != focus }))
  case list.length(peers) {
    n if n > max_peers -> Error(TooManyPeers)
    n -> advance(Context(None, None, n), focus, peers, as_of, read, decide)
  }
}

fn advance(
  context: Context,
  focus: ServiceId,
  peers: List(ServiceId),
  as_of: Timestamp,
  read: Reader,
  decide: fn(Context) -> Decision,
) -> Result(Report, RunError) {
  let from = timestamp.subtract(as_of, duration.seconds(120))
  case decide(context), context.focus, context.peers {
    ReadFocus, None, None ->
      advance(
        Context(..context, focus: Some(read_one(focus, from, as_of, read))),
        focus,
        peers,
        as_of,
        read,
        decide,
      )

    ReadPeers, Some(Evidence(_, Observed(ServiceCheck(status: Down, ..)))), None
      if context.available_peers > 0
    -> {
      let evidence =
        list.map(peers, fn(peer) { read_one(peer, from, as_of, read) })
      advance(
        Context(..context, peers: Some(evidence)),
        focus,
        peers,
        as_of,
        read,
        decide,
      )
    }

    Finish, Some(primary), peers -> {
      let comparisons = option.unwrap(peers, [])
      Ok(Report(
        classify(primary, comparisons),
        [primary, ..comparisons],
        from,
        as_of,
      ))
    }

    _, _, _ -> Error(InvalidDecision)
  }
}

fn read_one(
  id: ServiceId,
  from: Timestamp,
  to: Timestamp,
  read: Reader,
) -> Evidence {
  let reading = case read(id, from, to) {
    Ok(Some(check)) ->
      case
        check.service_id == id
        && timestamp.compare(check.checked_at, from) != order.Lt
        && timestamp.compare(check.checked_at, to) != order.Gt
      {
        True -> Observed(check)
        False -> Unavailable
      }
    Ok(None) -> NoSample
    Error(_) -> Unavailable
  }
  Evidence(id, reading)
}

fn classify(primary: Evidence, peers: List(Evidence)) -> Finding {
  case primary.reading {
    Observed(ServiceCheck(status: Up, ..)) -> NoFailureObserved
    NoSample | Unavailable -> InsufficientEvidence
    Observed(ServiceCheck(status: Down, ..)) -> {
      case
        list.any(peers, fn(peer) {
          case peer.reading {
            Observed(ServiceCheck(status: Down, ..)) -> True
            _ -> False
          }
        })
      {
        True -> FailureAlsoObservedInPeers
        False ->
          case
            list.any(peers, fn(peer) {
              case peer.reading {
                Observed(_) -> True
                _ -> False
              }
            })
          {
            True -> FailureNotObservedInSampledPeers
            False -> FailureWithoutPeerEvidence
          }
      }
    }
  }
}
