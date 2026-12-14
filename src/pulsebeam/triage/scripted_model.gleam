import gleam/option.{None, Some}
import pulsebeam/service_check.{Down, ServiceCheck}
import pulsebeam/triage.{
  type Context, type Decision, Context, Evidence, Finish, Observed, ReadFocus,
  ReadPeers,
}

/// Offline stand-in for a model. No key, network, or nondeterminism.
pub fn decide(context: Context) -> Decision {
  case context {
    Context(focus: None, ..) -> ReadFocus
    Context(
      focus: Some(Evidence(_, Observed(ServiceCheck(status: Down, ..)))),
      peers: None,
      available_peers: n,
    )
      if n > 0
    -> ReadPeers
    _ -> Finish
  }
}
