@external(erlang, "pulsebeam_http_server_ffi", "start")
pub fn start(status: Int) -> Result(Int, String)

@external(erlang, "pulsebeam_http_server_ffi", "start")
pub fn start_n(status: Int, requests: Int) -> Result(Int, String)

@external(erlang, "pulsebeam_http_server_ffi", "start_expected")
pub fn start_expected(
  method: String,
  payload: String,
  content_type: String,
  response: String,
) -> Result(Int, String)

@external(erlang, "pulsebeam_http_server_ffi", "start_expected")
pub fn start_expected_bits(
  method: String,
  payload: String,
  content_type: String,
  response: BitArray,
) -> Result(Int, String)
