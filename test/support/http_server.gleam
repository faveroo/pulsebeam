@external(erlang, "pulsebeam_http_server_ffi", "start")
pub fn start(status: Int) -> Result(Int, String)

@external(erlang, "pulsebeam_http_server_ffi", "start")
pub fn start_n(status: Int, requests: Int) -> Result(Int, String)
