import envoy
import gleam/erlang/process
import gleam/int
import gleam/io
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/time/duration
import gleam/time/timestamp.{type Timestamp}
import pulsebeam/cli_args
import pulsebeam/infrastructure/postgres/connection
import pulsebeam/service
import pulsebeam/service_check
import pulsebeam/triage/history_rule.{type Action, type Evidence, type Reading}
import pulsebeam/triage/postgres_history

const usage =
  "Uso: gleam run -m pulsebeam/triage/cli -- <serviço-uuid> <agora|data-RFC3339> [outros-uuid ...]"

pub fn main() -> Nil {
  case cli_args.get() {
    ["--help"] -> io.println(usage)
    [focus, at, ..peers] -> {
      case
        service.service_id_from_string(focus),
        cli_args.reference_time(at),
        list.try_map(peers, service.service_id_from_string)
      {
        Ok(id), Ok(as_of), Ok(peers) -> run(id, as_of, peers)
        _, _, _ ->
          cli_args.fail(
            "Informe UUIDs válidos e use agora ou uma data RFC3339.",
          )
      }
    }
    _ -> cli_args.fail(usage)
  }
}

fn run(id, as_of, peers) -> Nil {
  case
    list.length(list.unique(list.filter(peers, fn(peer) { peer != id }))) > 5
  {
    True -> cli_args.fail("Compare no máximo cinco outros serviços.")
    False ->
      case envoy.get("PULSEBEAM_TRIAGE_DATABASE_URL") {
        Error(_) ->
          cli_args.fail(
            "Configure PULSEBEAM_TRIAGE_DATABASE_URL com uma conta somente de leitura.",
          )
        Ok(url) ->
          case connection.start(process.new_name("pulsebeam_triage"), url) {
            Error(_) ->
              cli_args.fail("Não foi possível iniciar a conexão de triagem.")
            Ok(database) ->
              case
                history_rule.investigate(
                  id,
                  peers,
                  as_of,
                  postgres_history.new(database),
                )
              {
                Error(_) ->
                  cli_args.fail("Compare no máximo cinco outros serviços.")
                Ok(report) -> {
                  io.println(
                    "Triagem | "
                    <> time(report.window_start)
                    <> " até "
                    <> time(report.as_of),
                  )
                  show_service("Alvo", report.focus)
                  list.each(report.peers, fn(evidence) {
                    show_service("Comparado", evidence)
                  })
                  show_ids("Início compatível", report.coincident)
                  show_ids("Início em outra janela", report.separate)
                  show_ids(
                    "Sem evidência temporal suficiente",
                    report.uncertain,
                  )
                  io.println("Próximo passo: " <> next_step(report.action))
                  io.println("A triagem não confirma causa raiz.")
                }
              }
          }
      }
  }
}

fn show_service(label: String, evidence: Evidence) -> Nil {
  io.println(
    label
    <> " "
    <> service.service_id_to_string(evidence.service_id)
    <> ": "
    <> show_reading(evidence.reading),
  )
}

fn show_ids(label, ids) -> Nil {
  list.each(ids, fn(id) {
    io.println(label <> ": " <> service.service_id_to_string(id))
  })
}

fn show_reading(reading: Reading) -> String {
  case reading {
    history_rule.Missing -> "sem verificações nessa janela"
    history_rule.Stale(check) ->
      "última verificação antiga: " <> observation(check)
    history_rule.Unavailable(history_rule.TooManySamples) ->
      "limite de amostras excedido; evidência não utilizada"
    history_rule.Unavailable(history_rule.InconsistentSamples) ->
      "amostras inconsistentes; evidência não utilizada"
    history_rule.Unavailable(history_rule.ReadFailed) -> "consulta indisponível"
    history_rule.Current(latest, onset, earlier_down) ->
      observation(latest)
      <> show_onset(onset)
      <> show_prior_failure(earlier_down)
  }
}

fn show_onset(onset: Option(history_rule.Onset)) -> String {
  case onset {
    None -> ""
    Some(history_rule.Onset(up, down)) ->
      " | último UP: "
      <> observation(up)
      <> " | primeiro DOWN: "
      <> observation(down)
  }
}

fn show_prior_failure(earlier: Option(service_check.ServiceCheck)) -> String {
  case earlier {
    None -> ""
    Some(check) -> " | falha anterior: " <> observation(check)
  }
}

fn observation(check: service_check.ServiceCheck) -> String {
  let outcome = case check.outcome {
    service_check.HttpInvalidJson(http) ->
      "HTTP " <> int.to_string(http) <> " (JSON inválido)"
    service_check.HttpJsonMismatch(http) ->
      "HTTP " <> int.to_string(http) <> " (campos JSON diferentes)"
    service_check.HttpBodyUnavailable(http) ->
      "HTTP " <> int.to_string(http) <> " (corpo indisponível para validação)"
    service_check.HttpContentMismatch(http) ->
      "HTTP " <> int.to_string(http) <> " (conteúdo esperado não confirmado)"
    service_check.HttpResponse(http) -> "HTTP " <> int.to_string(http)
    service_check.Failure(reason) ->
      case reason {
        service_check.Timeout -> "timeout"
        service_check.ConnectionFailed -> "falha de conexão"
        service_check.InvalidRequest -> "requisição inválida"
        service_check.InvalidResponse -> "resposta inválida"
        service_check.CredentialUnavailable -> "credencial indisponível"
        service_check.DestinationDenied -> "destino bloqueado pela política"
      }
  }
  let status = case check.status {
    service_check.Up -> "UP"
    service_check.Down -> "DOWN"
  }
  time(check.checked_at) <> " " <> status <> " (" <> outcome <> ")"
}

fn time(value: Timestamp) -> String {
  timestamp.to_rfc3339(value, duration.seconds(0))
}

fn next_step(action: Action) -> String {
  case action {
    history_rule.InspectTarget ->
      "investigue o alvo primeiro; a falha não apareceu nas outras amostras recentes utilizáveis."
    history_rule.InspectShared ->
      "verifique dependências compartilhadas; os intervalos de início são compatíveis."
    history_rule.SplitIncidents ->
      "investigue separadamente as falhas com janelas de início distintas."
    history_rule.GetEvidence ->
      "colete mais verificações antes de concluir quais falhas estão relacionadas."
    history_rule.CheckRecovery ->
      "confirme se a recuperação do serviço alvo se mantém."
    history_rule.NoFailure ->
      "nenhuma falha do alvo foi observada nas amostras consultadas."
  }
}
