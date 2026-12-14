import envoy
import gleam/dynamic/decode
import pog

/// Only the migration's snapshot (not later service creation) can opt an
/// unconfigured existing installation in. Invalid values and read errors
/// resolve to private.
pub fn enabled(database: pog.Connection) -> Bool {
  case envoy.get("PULSEBEAM_STATUS_ENABLED") {
    Ok("true") -> True
    Ok("") | Error(_) ->
      case
        pog.query("SELECT was_published FROM status_upgrade_default")
        |> pog.returning(decode.at([0], decode.bool))
        |> pog.execute(database)
      {
        Ok(pog.Returned(_, [True])) -> True
        _ -> False
      }
    Ok(_) -> False
  }
}
