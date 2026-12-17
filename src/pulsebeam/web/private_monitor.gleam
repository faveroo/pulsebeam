import gleam/float
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/string
import gleam/time/duration
import gleam/time/timestamp.{type Timestamp}
import pog
import pulsebeam/infrastructure/postgres/metrics_repository
import pulsebeam/infrastructure/postgres/service_check_repository as checks
import pulsebeam/monitor_freshness
import pulsebeam/service.{type Service}
import pulsebeam/service_check.{type ServiceCheck}
import pulsebeam/uptime
import pulsebeam/web/icons
import pulsebeam/web/render

pub type MonitorState {
  Down
  Stale
  NoData
  Unavailable
  Up
  Paused
}

pub fn state(
  config: Service,
  latest: Option(ServiceCheck),
  at: Timestamp,
) -> MonitorState {
  case service.is_enabled(config), latest {
    False, _ -> Paused
    True, None -> NoData
    True, Some(check) -> {
      case
        monitor_freshness.is_stale(
          service.interval_seconds(config),
          check.checked_at,
          at,
        ),
        check.status
      {
        True, _ -> Stale
        False, service_check.Up -> Up
        False, service_check.Down -> Down
      }
    }
  }
}

fn label(state: MonitorState) -> String {
  case state {
    Down -> "down"
    Stale -> "stale"
    NoData -> "no-data"
    Unavailable -> "unavailable"
    Up -> "up"
    Paused -> "paused"
  }
}

fn rank(state: MonitorState) -> Int {
  case state {
    Down -> 0
    Stale -> 1
    Unavailable -> 2
    NoData -> 3
    Up -> 4
    Paused -> 5
  }
}

fn load(
  db: pog.Connection,
  config: Service,
  at: Timestamp,
) -> #(MonitorState, Option(ServiceCheck)) {
  case
    checks.latest_between(
      db,
      service.id(config),
      timestamp.from_unix_seconds(0),
      at,
    )
  {
    Ok(latest) -> #(state(config, latest, at), latest)
    Error(_) ->
      case service.is_enabled(config) {
        True -> #(Unavailable, None)
        False -> #(Paused, None)
      }
  }
}

fn latency(check: ServiceCheck) -> String {
  case check.latency_ms {
    Some(ms) -> int.to_string(ms) <> " ms"
    None -> "—"
  }
}

fn http_code(check: ServiceCheck) -> String {
  case check.outcome {
    service_check.HttpResponse(code)
    | service_check.HttpContentMismatch(code)
    | service_check.HttpInvalidJson(code)
    | service_check.HttpJsonMismatch(code)
    | service_check.HttpBodyUnavailable(code) -> int.to_string(code)
    service_check.Failure(_) -> "—"
  }
}

fn reason(check: ServiceCheck) -> String {
  case check.outcome, check.status {
    service_check.HttpContentMismatch(_), _ ->
      "Conteúdo esperado não pôde ser confirmado"
    service_check.HttpInvalidJson(_), _ -> "Resposta não contém JSON válido"
    service_check.HttpJsonMismatch(_), _ -> "Campos JSON diferentes do esperado"
    service_check.HttpBodyUnavailable(_), _ ->
      "Corpo da resposta indisponível para validação"
    service_check.HttpResponse(_), service_check.Up -> "Resposta validada"
    service_check.HttpResponse(401), service_check.Down ->
      "Autenticação exigida ou recusada (HTTP 401)"
    service_check.HttpResponse(403), service_check.Down ->
      "Acesso proibido (HTTP 403)"
    service_check.HttpResponse(_), service_check.Down ->
      "Código HTTP diferente do esperado"
    service_check.Failure(service_check.Timeout), _ -> "Tempo limite excedido"
    service_check.Failure(service_check.ConnectionFailed), _ ->
      "Falha de conexão"
    service_check.Failure(service_check.InvalidRequest), _ ->
      "Requisição inválida ou bloqueada"
    service_check.Failure(service_check.CredentialUnavailable), _ ->
      "Credencial indisponível ou bloqueada"
    service_check.Failure(service_check.DestinationDenied), _ ->
      "Destino bloqueado pela política de rede"
    service_check.Failure(service_check.InvalidResponse), _ ->
      "Resposta inválida"
  }
}

fn time_html(at: Timestamp) -> String {
  "<time datetime='"
  <> render.escape(timestamp.to_rfc3339(at, duration.seconds(0)))
  <> "'>"
  <> render.escape(
    timestamp.to_rfc3339(at, duration.seconds(0))
    |> string.slice(0, 19)
    |> string.replace("T", " "),
  )
  <> "</time>"
}

fn state_note(state: MonitorState, latest: Option(ServiceCheck)) -> String {
  case state, latest {
    Paused, _ -> "Verificações pausadas"
    Stale, Some(check) ->
      "Último resultado: "
      <> case check.status {
        service_check.Up -> "Up"
        service_check.Down -> "Down"
      }
    NoData, _ -> "Aguardando primeira verificação"
    Unavailable, _ -> "Não foi possível consultar o histórico"
    _, Some(check) -> reason(check)
    _, None -> "Sem verificações"
  }
}

fn readout(name: String, value: String) -> String {
  "<div><dt>" <> name <> "</dt><dd>" <> value <> "</dd></div>"
}

fn observation(latest: Option(ServiceCheck)) -> String {
  case latest {
    Some(check) ->
      readout("HTTP", http_code(check))
      <> readout("Latência", latency(check))
      <> readout("Última verificação (UTC)", time_html(check.checked_at))
    None ->
      readout("HTTP", "—")
      <> readout("Latência", "—")
      <> readout("Última verificação (UTC)", "—")
  }
}

pub fn dashboard(
  db: pog.Connection,
  services: List(Service),
  at: Timestamp,
) -> String {
  let entries =
    list.map(services, fn(config) {
      let #(current, latest) = load(db, config, at)
      #(config, current, latest)
    })
  let entries =
    list.sort(entries, fn(a, b) { int.compare(rank(a.1), rank(b.1)) })
  let count = fn(current) {
    entries |> list.count(fn(entry) { entry.1 == current }) |> int.to_string
  }
  let summary =
    list.map([Down, Stale, Unavailable, NoData, Up, Paused], fn(current) {
      "<div class='monitor-count "
      <> label(current)
      <> case count(current) {
        "0" -> " quiet"
        _ -> ""
      }
      <> "'><strong>"
      <> count(current)
      <> "</strong>"
      <> render.status_badge(label(current))
      <> "</div>"
    })
    |> string.concat
  let rows =
    list.map(entries, fn(entry) {
      let #(config, current, latest) = entry
      "<li><a class='monitor-row "
      <> label(current)
      <> "' href='/my/"
      <> service.service_id_to_string(service.id(config))
      <> "'><div class='monitor-primary'><strong>"
      <> render.escape(service.name(config))
      <> "</strong><span class='method-chip'>"
      <> service.request_config(config).method
      <> "</span><small>"
      <> state_note(current, latest)
      <> "</small></div><div class='monitor-state'>"
      <> render.status_badge(label(current))
      <> "</div><dl class='monitor-readouts'>"
      <> observation(latest)
      <> "</dl>"
      <> icons.svg(icons.ArrowRight)
      <> "</a></li>"
    })
    |> string.concat
  case entries {
    [] ->
      "<div class='monitor-empty'><h3>Comece monitorando um endpoint</h3><p>Cadastre um serviço para acompanhar as respostas, detectar falhas e consultar o histórico.</p><a class='button button-primary' href='/my/new'>Adicionar primeiro serviço</a></div>"
    _ ->
      "<div class='monitor-summary' aria-label='Resumo dos serviços'>"
      <> summary
      <> "</div><div class='monitor-toolbar'><h3>Monitores ("
      <> int.to_string(list.length(entries))
      <> ")</h3><p class='muted monitor-order'>"
      <> icons.svg(icons.Activity)
      <> " Prioridade: falhas primeiro</p></div><div class='monitor-columns' aria-hidden='true'><span>Serviço</span><span>Estado</span><div class='monitor-readouts'><span>HTTP</span><span>Latência</span><span>Última verificação (UTC)</span></div><span></span></div><ul class='monitor-list'>"
      <> rows
      <> "</ul>"
  }
}

fn history(rows: List(ServiceCheck)) -> String {
  case rows {
    [] -> "<p class='empty'>Nenhuma verificação nas últimas 24 horas.</p>"
    _ -> {
      let bars =
        rows
        |> list.reverse
        |> list.map(fn(check) {
          let status = case check.status {
            service_check.Up -> "up"
            service_check.Down -> "down"
          }
          "<span class='trend-sample "
          <> status
          <> "' title='"
          <> render.escape(timestamp.to_http_date(check.checked_at))
          <> " · "
          <> status
          <> "'></span>"
        })
        |> string.concat
      let cells =
        list.map(rows, fn(check) {
          let status = case check.status {
            service_check.Up -> "up"
            service_check.Down -> "down"
          }
          "<tr><td>"
          <> time_html(check.checked_at)
          <> "</td><td>"
          <> render.status_badge(status)
          <> "</td><td>"
          <> http_code(check)
          <> "</td><td>"
          <> latency(check)
          <> "</td><td>"
          <> reason(check)
          <> "</td></tr>"
        })
        |> string.concat
      "<figure><div class='monitor-trend' aria-hidden='true'>"
      <> bars
      <> "</div><figcaption>Até 30 verificações recentes, da mais antiga à mais nova. Consulte os horários exatos na tabela.</figcaption></figure><div class='table-wrap' tabindex='0' role='region' aria-label='Histórico privado'><table><caption>Últimas verificações (até 30)</caption><thead><tr><th scope='col'>Horário UTC</th><th scope='col'>Estado</th><th scope='col'>HTTP</th><th scope='col'>Latência</th><th scope='col'>Diagnóstico</th></tr></thead><tbody>"
      <> cells
      <> "</tbody></table></div>"
    }
  }
}

fn round(value: Float) -> String {
  float.to_string(int.to_float(float.round(value *. 10.0)) /. 10.0)
}

pub fn detail(db: pog.Connection, config: Service, at: Timestamp) -> String {
  let id = service.id(config)
  let #(current, latest) = load(db, config, at)
  let report = case
    metrics_repository.summarize(db, id, uptime.Last24Hours, at)
  {
    Ok(summary) -> {
      let average = case summary.average_latency_ms {
        Some(value) -> round(value) <> " ms"
        None -> "—"
      }
      let available = case summary.uptime {
        uptime.Available(value) -> round(value) <> "%"
        uptime.NotAvailable -> "Sem cobertura"
      }
      "<dl class='monitor-kpis'>"
      <> readout("Disponibilidade · 24h", available)
      <> readout("Latência média · 24h", average)
      <> readout("Verificações · 24h", int.to_string(summary.total_checks))
      <> "</dl><p class='muted'>Disponibilidade calculada a partir das verificações registradas; não representa cobertura contínua.</p>"
    }
    Error(_) -> "<p>Métricas indisponíveis.</p>"
  }
  let recent = case
    checks.between_limited(
      db,
      id,
      timestamp.subtract(at, duration.hours(24)),
      at,
      Some(30),
    )
  {
    Ok(rows) -> history(rows)
    Error(_) -> "<p>Histórico indisponível.</p>"
  }
  "<section class='card monitor-detail "
  <> label(current)
  <> "'><header><div><h2>Último resultado</h2><p class='monitor-note'>"
  <> state_note(current, latest)
  <> "</p></div>"
  <> render.status_badge(label(current))
  <> "</header><dl class='monitor-readouts'>"
  <> observation(latest)
  <> readout("Método atual", service.request_config(config).method)
  <> readout(
    "HTTP esperado (configuração atual)",
    int.to_string(service.expected_status(config)),
  )
  <> readout(
    "Intervalo atual",
    int.to_string(service.interval_seconds(config)) <> " s",
  )
  <> "</dl><p class='monitor-endpoint'><span>Endpoint</span><code>"
  <> render.escape(service.url(config))
  <> "</code></p><p class='muted'>"
  <> case
    service.request_config(config).expected_body_mode,
    service.request_config(config).expected_body
  {
    "json_fields", _ -> "Validação atual: código HTTP e campos JSON."
    _, "" -> "Validação atual: código HTTP."
    _, _ -> "Validação atual: código HTTP e trecho literal."
  }
  <> case service.has_bearer_token(config) {
    True -> " Autenticação Bearer configurada."
    False -> ""
  }
  <> "</p></section><section class='card'><h2>Desempenho nas últimas 24h</h2>"
  <> report
  <> recent
  <> "</section>"
}
