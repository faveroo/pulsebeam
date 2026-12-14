import gleam/io
import gleam/time/timestamp.{type Timestamp}

@external(erlang, "pulsebeam_cli_ffi", "arguments")
pub fn get() -> List(String)

@external(erlang, "erlang", "halt")
fn halt(status: Int) -> Nil

pub fn reference_time(at: String) -> Result(Timestamp, Nil) {
  case at {
    "agora" -> Ok(timestamp.system_time())
    _ -> timestamp.parse_rfc3339(at)
  }
}

pub fn fail(message: String) -> Nil {
  io.println_error(message)
  halt(1)
}
