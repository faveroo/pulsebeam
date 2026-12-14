import gleam/int
import gleam/option.{type Option, None, Some}
import gleam/time/timestamp.{type Timestamp}
import pulsebeam/uptime.{type Uptime}

pub type Summary {
  Summary(
    from: Timestamp,
    as_of: Timestamp,
    total_checks: Int,
    up_checks: Int,
    latency_samples: Int,
    average_latency_ms: Option(Float),
    uptime: Uptime,
  )
}

/// Averages measurable HTTP responses, even when their status was unexpected.
/// Missing or failed transport samples do not count as zero.
pub fn summarize(
  from: Timestamp,
  as_of: Timestamp,
  total_checks: Int,
  up_checks: Int,
  latency_samples: Int,
  latency_total_ms: Int,
  history_covers_start: Bool,
) -> Summary {
  let average_latency_ms = case latency_samples {
    0 -> None
    _ -> Some(int.to_float(latency_total_ms) /. int.to_float(latency_samples))
  }
  let availability = case history_covers_start {
    False -> uptime.NotAvailable
    True -> uptime.from_counts(up_checks, total_checks)
  }
  Summary(
    from,
    as_of,
    total_checks,
    up_checks,
    latency_samples,
    average_latency_ms,
    availability,
  )
}
