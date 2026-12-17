import envoy
import gleam/erlang/process
import gleam/int
import gleam/io
import gleam/list
import pog
import pulsebeam/infrastructure/postgres/connection
import pulsebeam/infrastructure/postgres/history_retention
import pulsebeam/infrastructure/postgres/service_repository
import pulsebeam/monitoring/controller
import pulsebeam/monitoring/runtime
import pulsebeam/repository/persistence_error.{type PersistenceError}
import pulsebeam/service

const refresh_ms = 5000

type MainEvent {
  Stored(Result(Nil, PersistenceError))
  Refresh
}

pub fn main() -> Nil {
  case envoy.get("PULSEBEAM_DATABASE_URL") {
    Error(_) -> io.println("PULSEBEAM_DATABASE_URL não foi configurado")

    Ok(database_url) -> {
      let pool_name = process.new_name("pulsebeam_monitoring")
      case connection.start(pool_name, database_url) {
        Error(_) -> io.println("Não foi possível iniciar o PostgreSQL")
        Ok(database) -> run(database)
      }
    }
  }
}

fn run(database: pog.Connection) -> Nil {
  let outcomes = process.new_subject()
  let refresh = process.new_subject()
  let selector =
    process.new_selector()
    |> process.select_map(outcomes, Stored)
    |> process.select(refresh)

  io.println(
    "PulseBeam iniciado. Atualização de configuração a cada 5 segundos.",
  )
  process.send(refresh, Refresh)
  consume(database, outcomes, refresh, selector, controller.new(), 0)
}

fn consume(
  database: pog.Connection,
  outcomes: process.Subject(Result(Nil, PersistenceError)),
  refresh: process.Subject(MainEvent),
  selector: process.Selector(MainEvent),
  state: controller.Controller,
  previous_invalid_rows: Int,
) -> Nil {
  case process.selector_receive_forever(selector) {
    Stored(outcome) -> {
      case outcome {
        Ok(Nil) -> Nil
        Error(_) -> io.println("Falha ao persistir uma verificação.")
      }
      consume(
        database,
        outcomes,
        refresh,
        selector,
        state,
        previous_invalid_rows,
      )
    }
    Refresh -> {
      history_retention.run(database)
      let snapshot = service_repository.monitoring_snapshot(database)
      let invalid_rows = case snapshot {
        Ok(report) -> report.invalid_rows
        Error(_) -> previous_invalid_rows
      }
      case invalid_rows > 0 && invalid_rows != previous_invalid_rows {
        True ->
          io.println(
            "Configurações inválidas ignoradas: " <> int.to_string(invalid_rows),
          )
        False -> Nil
      }
      let #(state, events) =
        controller.tick(
          state,
          fn() {
            case snapshot {
              Ok(report) -> Ok(report.services)
              Error(error) -> Error(error)
            }
          },
          fn(config) { runtime.start_live(config, database, outcomes) },
        )
      list.each(list.reverse(events), log_event)
      let _ = process.send_after(refresh, refresh_ms, Refresh)
      consume(database, outcomes, refresh, selector, state, invalid_rows)
    }
  }
}

fn log_event(event: controller.Event) -> Nil {
  case event {
    controller.LoadFailed(_) ->
      io.println("Falha ao carregar serviços; mantendo a configuração ativa.")
    controller.Started(id) -> log_service("Monitor iniciado: ", id)
    controller.StartFailed(id) -> log_service("Falha ao iniciar monitor: ", id)
    controller.Stopped(id) -> log_service("Monitor parado: ", id)
    controller.Failed(id) ->
      log_service("Pipeline interrompida; recuperação agendada: ", id)
  }
}

fn log_service(prefix: String, id: service.ServiceId) -> Nil {
  io.println(prefix <> service.service_id_to_string(id))
}
