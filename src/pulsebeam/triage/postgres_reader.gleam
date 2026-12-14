import gleam/result
import pog
import pulsebeam/infrastructure/postgres/service_check_repository as history
import pulsebeam/triage.{type Reader}

/// Only SELECT queries; callers should supply a read-only database role.
pub fn new(database: pog.Connection) -> Reader {
  fn(id, from, to) {
    history.latest_between(database, id, from, to)
    |> result.map_error(fn(_) { Nil })
  }
}
