import gleam/option.{None, Some}
import gleam/time/timestamp
import pulsebeam/service
import pulsebeam/service_check
import pulsebeam/web/private_monitor

fn config() -> service.Service {
  let assert Ok(config) =
    service.new("Example", "https://example.com", 200, 60, service.Private)
  config
}

pub fn distinguishes_missing_from_paused_test() {
  let at = timestamp.from_unix_seconds(500)
  assert private_monitor.state(config(), None, at) == private_monitor.NoData
  assert private_monitor.state(service.disable(config()), None, at)
    == private_monitor.Paused
}

pub fn marks_stale_after_two_intervals_and_grace_test() {
  let monitored = config()
  let at = timestamp.from_unix_seconds(500)
  let check = service_check.from_result(monitored, at, Ok(200), Some(40))
  assert private_monitor.state(
      monitored,
      Some(check),
      timestamp.from_unix_seconds(680),
    )
    == private_monitor.Up
  assert private_monitor.state(
      monitored,
      Some(check),
      timestamp.from_unix_seconds(681),
    )
    == private_monitor.Stale
  assert private_monitor.state(
      service.disable(monitored),
      Some(check),
      timestamp.from_unix_seconds(681),
    )
    == private_monitor.Paused
}

pub fn fresh_failure_does_not_become_up_when_stale_test() {
  let monitored = config()
  let at = timestamp.from_unix_seconds(500)
  let check = service_check.from_result(monitored, at, Ok(503), Some(40))
  assert private_monitor.state(monitored, Some(check), at)
    == private_monitor.Down
  assert private_monitor.state(
      monitored,
      Some(check),
      timestamp.from_unix_seconds(681),
    )
    == private_monitor.Stale
}
