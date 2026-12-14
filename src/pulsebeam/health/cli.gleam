import envoy
import gleam/erlang/process
import gleam/float
import gleam/int
import gleam/io
import gleam/list
import gleam/option.{None, Some}
import pulsebeam/cli_args
import pulsebeam/health_score
import pulsebeam/infrastructure/postgres/connection
import pulsebeam/infrastructure/postgres/health_repository
import pulsebeam/service

const usage =
  "Uso: gleam run -m pulsebeam/health/cli -- SERVICO_UUID [1..12] [agora|data-RFC3339]"

pub fn main() -> Nil {
  case cli_args.get() {
    ["--help"] -> io.println(usage)
    [raw_id] -> run(raw_id, "6", "agora")
    [raw_id, count] -> run(raw_id, count, "agora")
    [raw_id, count, at] -> run(raw_id, count, at)
    _ -> cli_args.fail(usage)
  }
}

fn run(raw_id: String, count: String, at: String) -> Nil {
  case
    service.service_id_from_string(raw_id),
    int.parse(count),
    cli_args.reference_time(at)
  {
    Ok(id), Ok(n), Ok(as_of) if n >= 1 && n <= 12 ->
      case envoy.get("PULSEBEAM_METRICS_DATABASE_URL") {
        Error(_) ->
          cli_args.fail(
            "Configure PULSEBEAM_METRICS_DATABASE_URL com acesso somente de leitura.",
          )
        Ok(url) ->
          case connection.start(process.new_name("pulsebeam_health"), url) {
            Error(_) ->
              cli_args.fail("Não foi possível iniciar a conexão de métricas.")
            Ok(database) ->
              case health_repository.history(database, id, as_of, n) {
                Error(_) ->
                  cli_args.fail("Não foi possível consultar o Health Score.")
                Ok(points) -> {
                  io.println(
                    "month,algorithm,health_score,observed_days,required_days,checks",
                  )
                  list.each(points, fn(point) {
                    let score = case point.score {
                      None -> "N/A"
                      Some(value) ->
                        float.to_string(
                          int.to_float(float.round(value *. 100.0)) /. 100.0,
                        )
                    }
                    io.println(
                      health_score.label(point.month)
                      <> ","
                      <> health_score.version
                      <> ","
                      <> score
                      <> ","
                      <> int.to_string(point.observed_days)
                      <> ","
                      <> int.to_string(point.required_days)
                      <> ","
                      <> int.to_string(point.checks),
                    )
                  })
                }
              }
          }
      }
    _, _, _ -> cli_args.fail(usage)
  }
}
