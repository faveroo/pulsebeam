import envoy
import gleam/erlang/process
import gleam/float
import gleam/int
import gleam/io
import gleam/option.{None, Some}
import gleam/time/duration
import gleam/time/timestamp.{type Timestamp}
import pulsebeam/cli_args
import pulsebeam/infrastructure/postgres/connection
import pulsebeam/infrastructure/postgres/metrics_repository
import pulsebeam/metrics
import pulsebeam/service
import pulsebeam/uptime.{type UptimePeriod, Last24Hours, Last30Days, Last7Days}

const usage =
  "Uso: gleam run -m pulsebeam/metrics/cli -- <serviço-uuid> <24h|7d|30d> [agora|data-RFC3339]"

pub fn main() -> Nil {
  case cli_args.get() {
    ["--help"] -> io.println(usage)
    [id, period] -> read(id, period, "agora")
    [id, period, at] -> read(id, period, at)
    _ -> cli_args.fail(usage)
  }
}

fn parse_period(period: String) -> Result(UptimePeriod, Nil) {
  case period {
    "24h" -> Ok(Last24Hours)
    "7d" -> Ok(Last7Days)
    "30d" -> Ok(Last30Days)
    _ -> Error(Nil)
  }
}

fn read(id, period, at) -> Nil {
  case
    service.service_id_from_string(id),
    parse_period(period),
    cli_args.reference_time(at)
  {
    Ok(id), Ok(period), Ok(as_of) ->
      case envoy.get("PULSEBEAM_METRICS_DATABASE_URL") {
        Error(_) ->
          cli_args.fail(
            "Configure PULSEBEAM_METRICS_DATABASE_URL com uma conta somente de leitura.",
          )
        Ok(url) ->
          case connection.start(process.new_name("pulsebeam_metrics"), url) {
            Error(_) ->
              cli_args.fail("Não foi possível iniciar a conexão de métricas.")
            Ok(database) ->
              case metrics_repository.summarize(database, id, period, as_of) {
                Ok(summary) -> print(summary)
                Error(_) ->
                  cli_args.fail(
                    "Não foi possível consultar as métricas no PostgreSQL.",
                  )
              }
          }
      }
    _, _, _ -> cli_args.fail(usage)
  }
}

fn print(summary: metrics.Summary) -> Nil {
  io.println(
    "Período: " <> time(summary.from) <> " até " <> time(summary.as_of),
  )
  io.println(
    "Verificações: "
    <> int.to_string(summary.total_checks)
    <> " (UP: "
    <> int.to_string(summary.up_checks)
    <> ")",
  )
  let availability = case summary.uptime {
    uptime.Available(value) -> format_value(value) <> "%"
    uptime.NotAvailable -> "N/A"
  }
  let average = case summary.average_latency_ms {
    Some(value) -> format_value(value) <> " ms"
    None -> "N/A"
  }
  io.println("Disponibilidade: " <> availability)
  io.println(
    "Latência média: "
    <> average
    <> " ("
    <> int.to_string(summary.latency_samples)
    <> " amostras)",
  )
}

fn format_value(value: Float) -> String {
  let rounded = float.round(value *. 100.0)
  float.to_string(int.to_float(rounded) /. 100.0)
}

fn time(value: Timestamp) -> String {
  timestamp.to_rfc3339(value, duration.seconds(0))
}
