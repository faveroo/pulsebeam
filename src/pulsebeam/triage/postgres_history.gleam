import gleam/list
import gleam/option.{Some}
import pog
import pulsebeam/infrastructure/postgres/service_check_repository as checks
import pulsebeam/triage/history_rule.{type Reader, ReadFailed, TooManySamples}

const row_cap = 512

/// SELECT only. The extra row detects truncated evidence rather than
/// reporting on an incomplete interval. Use a database role with SELECT only.
pub fn new(database: pog.Connection) -> Reader {
  fn(id, from, to) {
    case checks.between_limited(database, id, from, to, Some(row_cap + 1)) {
      Ok(rows) ->
        case list.length(rows) > row_cap {
          True -> Error(TooManySamples)
          False -> Ok(rows)
        }
      Error(_) -> Error(ReadFailed)
    }
  }
}
