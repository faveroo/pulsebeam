import gleam/dict.{type Dict}
import gleam/erlang/process
import gleam/list
import pulsebeam/monitoring/reconciler
import pulsebeam/monitoring/runtime
import pulsebeam/repository/persistence_error.{type PersistenceError}
import pulsebeam/service

pub opaque type Controller {
  Controller(entries: Dict(service.ServiceId, Entry))
}

type Entry {
  Active(
    config: service.Service,
    pipeline: runtime.Runtime,
    pids: List(process.Pid),
  )
  Retiring(pids: List(process.Pid))
}

pub type Event {
  LoadFailed(PersistenceError)
  Started(service.ServiceId)
  StartFailed(service.ServiceId)
  Stopped(service.ServiceId)
  Failed(service.ServiceId)
}

pub fn new() -> Controller {
  Controller(dict.new())
}

/// Run one reconciliation. Failed reads never imply deletion or disablement.
/// Retiring processes reserve their service ID until all have exited.
pub fn tick(
  controller: Controller,
  load: fn() -> Result(List(service.Service), PersistenceError),
  start: fn(service.Service) -> Result(runtime.Runtime, Nil),
) -> #(Controller, List(Event)) {
  let #(state, events) = reap(controller)
  case load() {
    Error(error) -> #(state, [LoadFailed(error), ..events])
    Ok(configs) -> {
      let desired = reconciler.desired(configs)
      let #(state, events) = stop_changed(state, desired, events)
      list.fold(dict.to_list(desired), #(state, events), fn(acc, pair) {
        let #(state, events) = acc
        let #(id, config) = pair
        case dict.has_key(state.entries, id) || dict.size(state.entries) >= 64 {
          True -> acc
          False ->
            case start(config) {
              Error(_) -> #(state, [StartFailed(id), ..events])
              Ok(pipeline) ->
                case runtime.process_ids(pipeline) {
                  Ok(pids) -> #(
                    Controller(dict.insert(
                      state.entries,
                      id,
                      Active(config, pipeline, pids),
                    )),
                    [Started(id), ..events],
                  )
                  Error(_) -> {
                    runtime.stop(pipeline)
                    #(state, [StartFailed(id), ..events])
                  }
                }
            }
        }
      })
    }
  }
}

fn reap(controller: Controller) -> #(Controller, List(Event)) {
  list.fold(dict.to_list(controller.entries), #(controller, []), fn(acc, pair) {
    let #(state, events) = acc
    let #(id, entry) = pair
    case entry {
      Retiring(pids) -> #(keep_until_dead(state, id, pids), events)
      Active(_, _, pids) ->
        case list.all(pids, process.is_alive) {
          True -> acc
          False -> {
            list.each(pids, process.kill)
            #(keep_until_dead(state, id, pids), [Failed(id), ..events])
          }
        }
    }
  })
}

fn stop_changed(
  controller: Controller,
  desired: Dict(service.ServiceId, service.Service),
  events: List(Event),
) -> #(Controller, List(Event)) {
  list.fold(
    dict.to_list(controller.entries),
    #(controller, events),
    fn(acc, pair) {
      let #(state, events) = acc
      let #(id, entry) = pair
      case entry {
        Retiring(_) -> acc
        Active(config, pipeline, pids) -> {
          let unchanged = case dict.get(desired, id) {
            Ok(next) -> reconciler.same_check_config(config, next)
            Error(_) -> False
          }
          case unchanged {
            True -> acc
            False -> {
              runtime.stop(pipeline)
              #(keep_until_dead(state, id, pids), [Stopped(id), ..events])
            }
          }
        }
      }
    },
  )
}

fn keep_until_dead(
  state: Controller,
  id: service.ServiceId,
  pids: List(process.Pid),
) -> Controller {
  case list.any(pids, process.is_alive) {
    True -> Controller(dict.insert(state.entries, id, Retiring(pids)))
    False -> Controller(dict.delete(state.entries, id))
  }
}

pub fn stop(controller: Controller) -> Nil {
  dict.to_list(controller.entries)
  |> list.each(fn(pair) {
    case pair.1 {
      Active(_, pipeline, pids) ->
        case list.all(pids, process.is_alive) {
          True -> runtime.stop(pipeline)
          False -> list.each(pids, process.kill)
        }
      Retiring(pids) -> list.each(pids, process.kill)
    }
  })
}
