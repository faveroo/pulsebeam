import gleam/int
import gleam/io
import gleam/list
import gleam/option.{None, Some}
import gleam/time/duration
import gleam/time/timestamp
import pulsebeam/check_history
import pulsebeam/service
import pulsebeam/service_check
import pulsebeam/triage
import pulsebeam/triage/scripted_model

pub fn main() -> Nil {
  let assert Ok(checkout) =
    service.new("checkout", "https://example.invalid", 200, 60, service.Private)
  let assert Ok(search) =
    service.new("busca", "https://example.invalid", 200, 60, service.Private)
  let assert Ok(catalog) =
    service.new("catálogo", "https://example.invalid", 200, 60, service.Private)
  let peers = [search, catalog]
  let at = timestamp.from_unix_seconds(1_800_000_000)
  run_demo("Falha em um serviço", checkout, peers, at, [200, 200])
  run_demo("Falhas em vários serviços", checkout, peers, at, [503, 503])
  run_demo("Sem dados recentes", checkout, peers, at, [])
}

fn run_demo(title, focus, peers, at, peer_codes) -> Nil {
  let history = case peer_codes {
    [] -> check_history.new()
    _ -> {
      let focus_sample = service_check.from_result(focus, at, Ok(503), None)
      list.fold(
        list.zip(peers, peer_codes),
        check_history.store(check_history.new(), focus_sample),
        fn(history, sample) {
          let peer_time = timestamp.subtract(at, duration.seconds(15))
          check_history.store(
            history,
            service_check.from_result(sample.0, peer_time, Ok(sample.1), None),
          )
        },
      )
    }
  }
  let reader = fn(id, from, to) {
    case check_history.for_service_between(history, id, from, to) {
      [last, ..] -> Ok(Some(last))
      [] -> Ok(None)
    }
  }
  let assert Ok(report) =
    triage.run(
      service.id(focus),
      list.map(peers, service.id),
      at,
      reader,
      scripted_model.decide,
    )
  io.println("\n" <> title)
  list.each(report.evidence, fn(evidence) {
    let assert Ok(config) =
      list.find([focus, ..peers], fn(config) {
        service.id(config) == evidence.service_id
      })
    io.println(
      "  " <> service.name(config) <> ": " <> show_reading(evidence.reading),
    )
  })
  io.println("  " <> show_finding(report.finding))
}

fn show_reading(reading: triage.Reading) -> String {
  case reading {
    triage.Observed(check) -> {
      let outcome = case check.outcome {
        service_check.HttpInvalidJson(code) ->
          "HTTP " <> int.to_string(code) <> " (JSON inválido)"
        service_check.HttpJsonMismatch(code) ->
          "HTTP " <> int.to_string(code) <> " (campos JSON diferentes)"
        service_check.HttpBodyUnavailable(code) ->
          "HTTP "
          <> int.to_string(code)
          <> " (corpo indisponível para validação)"
        service_check.HttpContentMismatch(code) ->
          "HTTP "
          <> int.to_string(code)
          <> " (conteúdo esperado não confirmado)"
        service_check.HttpResponse(code) -> "HTTP " <> int.to_string(code)
        service_check.Failure(_) -> "falha de transporte"
      }
      outcome
      <> " às "
      <> timestamp.to_rfc3339(check.checked_at, duration.seconds(0))
    }
    triage.NoSample -> "sem amostra na janela"
    triage.Unavailable -> "consulta indisponível"
  }
}

fn show_finding(finding: triage.Finding) -> String {
  case finding {
    triage.NoFailureObserved -> "A verificação mais recente não mostrou falha."
    triage.InsufficientEvidence ->
      "Não dá para concluir com as evidências disponíveis."
    triage.FailureWithoutPeerEvidence ->
      "Falha no serviço alvo, sem evidência de outros serviços nesta janela."
    triage.FailureAlsoObservedInPeers ->
      "Outros serviços também falharam. Vale verificar dependências compartilhadas; isso não confirma a causa."
    triage.FailureNotObservedInSampledPeers ->
      "A falha não apareceu nas outras amostras consultadas. Comece pelo serviço alvo."
  }
}
