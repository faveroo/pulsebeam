import gleam/time/timestamp.{type Timestamp}
import pulsebeam/service
import pulsebeam/service_check.{type ServiceCheckError}

pub type HttpTransport {
  HttpTransport(
    get: fn(String) -> Result(Int, ServiceCheckError),
    check: fn(service.Service) -> Result(#(Int, Bool), ServiceCheckError),
  )
}

pub type Clock {
  Clock(now: fn() -> Timestamp, monotonic_ms: fn() -> Int)
}

pub fn stub(
  get: fn(String) -> Result(Int, ServiceCheckError),
) -> HttpTransport {
  HttpTransport(get:, check: fn(config) {
    case get(service.url(config)) {
      Ok(code) -> Ok(#(code, True))
      Error(error) -> Error(error)
    }
  })
}
