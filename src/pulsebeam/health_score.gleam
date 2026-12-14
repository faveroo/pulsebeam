import gleam/float
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/time/calendar
import gleam/time/duration
import gleam/time/timestamp.{type Timestamp}

pub opaque type Month {
  Month(year: Int, number: Int)
}

pub type Point {
  Point(
    month: Month,
    checks: Int,
    observed_days: Int,
    required_days: Int,
    score: Option(Float),
  )
}

pub const version = "v1"

pub const latency_goal_ms = 500.0

fn month_at(timestamp: Timestamp) -> Month {
  let #(date, _) = timestamp.to_calendar(timestamp, duration.seconds(0))
  Month(date.year, calendar.month_to_int(date.month))
}

fn previous(month: Month) -> Month {
  case month {
    Month(year, 1) -> Month(year - 1, 12)
    Month(year, number) -> Month(year, number - 1)
  }
}

fn following(month: Month) -> Month {
  case month {
    Month(year, 12) -> Month(year + 1, 1)
    Month(year, number) -> Month(year, number + 1)
  }
}

pub fn closed_months(as_of: Timestamp, count: Int) -> List(Month) {
  list.fold(
    list.repeat(Nil, int.clamp(count, 0, 12)),
    #(month_at(as_of), []),
    fn(acc, _) {
      let earlier = previous(acc.0)
      #(earlier, [earlier, ..acc.1])
    },
  ).1
}

fn start(month: Month) -> Timestamp {
  let assert Ok(calendar_month) = calendar.month_from_int(month.number)
  timestamp.from_calendar(
    calendar.Date(month.year, calendar_month, 1),
    calendar.TimeOfDay(0, 0, 0, 0),
    duration.seconds(0),
  )
}

pub fn bounds(month: Month) -> #(Timestamp, Timestamp) {
  #(start(month), start(following(month)))
}

pub fn label(month: Month) -> String {
  int.to_string(month.year)
  <> "-"
  <> case month.number < 10 {
    True -> "0" <> int.to_string(month.number)
    False -> int.to_string(month.number)
  }
}

pub fn calculate(
  month: Month,
  checks: Int,
  up: Int,
  observed_days: Int,
  latency_samples: Int,
  latency_sum_ms: Int,
) -> Point {
  let #(from, until) = bounds(month)
  let days = duration.to_seconds(timestamp.difference(from, until)) /. 86_400.0
  let required = { float.round(days) * 7 + 9 } / 10
  let score = case observed_days >= required, checks > 0, up, latency_samples {
    False, _, _, _ | _, False, _, _ -> None
    True, True, 0, _ -> Some(0.0)
    True, True, _, 0 -> None
    True, True, _, _ -> {
      let availability = int.to_float(up) /. int.to_float(checks)
      let mean = int.to_float(latency_sum_ms) /. int.to_float(latency_samples)
      let latency = case mean <=. latency_goal_ms {
        True -> 1.0
        False -> latency_goal_ms /. mean
      }
      Some(100.0 *. availability *. { 0.8 +. 0.2 *. latency })
    }
  }
  Point(month, checks, observed_days, required, score)
}
