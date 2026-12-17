import envoy
import gleam/dynamic/decode
import gleam/int
import gleam/io
import pog

/// Disabled by default. A malformed explicit setting never deletes data.
pub fn run(database: pog.Connection) -> Nil {
  case envoy.get("PULSEBEAM_HISTORY_RETENTION_DAYS") {
    Error(_) | Ok("") | Ok("0") -> Nil
    Ok(value) ->
      case int.parse(value) {
        Ok(days) if days >= 220 && days <= 36_500 ->
          case
            pog.query("SELECT public.prune_old_service_checks($1)")
            |> pog.parameter(pog.int(days))
            |> pog.returning(decode.at([0], decode.int))
            |> pog.execute(database)
          {
            Ok(_) -> Nil
            Error(_) -> io.println_error("Failed to prune old history")
          }
        _ ->
          io.println_error("Invalid history retention days; pruning disabled")
      }
  }
}
