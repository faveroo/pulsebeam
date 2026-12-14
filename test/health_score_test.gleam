import gleam/option.{None, Some}
import gleam/time/timestamp
import pulsebeam/health_score

pub fn monthly_windows_use_utc_and_leap_days_test() {
  let assert Ok(as_of) = timestamp.parse_rfc3339("2024-03-01T00:00:00Z")
  let assert [january, february] = health_score.closed_months(as_of, 2)
  assert health_score.label(january) == "2024-01"
  assert health_score.label(february) == "2024-02"
  let assert Ok(from) = timestamp.parse_rfc3339("2024-02-01T00:00:00Z")
  assert health_score.bounds(february) == #(from, as_of)
  let point = health_score.calculate(february, 29, 29, 29, 29, 0)
  assert point.required_days == 21
  assert point.score == Some(100.0)
}

pub fn insufficient_coverage_or_missing_latency_does_not_invent_a_score_test() {
  let assert Ok(as_of) = timestamp.parse_rfc3339("2026-12-01T00:00:00Z")
  let assert [november] = health_score.closed_months(as_of, 1)
  assert health_score.calculate(november, 100, 100, 20, 100, 100).score == None
  assert health_score.calculate(november, 30, 30, 21, 0, 0).score == None
  assert health_score.calculate(november, 30, 0, 21, 0, 0).score == Some(0.0)
}

pub fn latency_penalty_does_not_give_back_availability_points_test() {
  let assert Ok(as_of) = timestamp.parse_rfc3339("2026-12-01T00:00:00Z")
  let assert [month] = health_score.closed_months(as_of, 1)
  let assert Some(fast) =
    health_score.calculate(month, 100, 80, 30, 100, 50_000).score
  let assert Some(slow) =
    health_score.calculate(month, 100, 80, 30, 100, 100_000).score
  assert fast == 80.0
  assert slow <. 73.0 && slow >. 71.0
}
