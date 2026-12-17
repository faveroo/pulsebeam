import gleam/int
import gleam/time/duration
import gleam/time/timestamp.{type Timestamp}

/// Freshness is distinct from the recorded check outcome. Allow one missed
/// interval and 60 seconds of scheduling grace; strictly beyond this is stale.
pub fn is_stale(
  interval_seconds: Int,
  checked_at: Timestamp,
  at: Timestamp,
) -> Bool {
  let threshold = interval_seconds * 2 + 60
  let age = duration.to_seconds(timestamp.difference(checked_at, at))
  age >. int.to_float(threshold)
}
