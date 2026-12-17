import envoy
import gleam/bytes_tree
import gleam/http/response.{type Response}
import gleam/json
import gleam/string
import mist.{type ResponseData}
import pulsebeam/web/icons
import pulsebeam/web/styles
import pulsebeam/web/theme

pub fn escape(value: String) -> String {
  value
  |> string.replace("&", "&amp;")
  |> string.replace("<", "&lt;")
  |> string.replace(">", "&gt;")
  |> string.replace("\"", "&quot;")
  |> string.replace("'", "&#39;")
}

pub fn send(
  status: Int,
  content_type: String,
  body: String,
) -> Response(ResponseData) {
  response.new(status)
  |> response.set_header("content-type", content_type)
  |> response.set_header("cache-control", "no-store")
  |> response.set_header("x-content-type-options", "nosniff")
  |> response.set_header("referrer-policy", "same-origin")
  |> response.set_header("x-frame-options", "DENY")
  |> response.set_header(
    "content-security-policy",
    "default-src 'none'; style-src 'unsafe-inline'; base-uri 'none'; frame-ancestors 'none'; form-action 'self'"
      <> case content_type {
      "text/html; charset=utf-8" -> theme.csp_directive
      _ -> ""
    },
  )
  |> response.set_body(mist.Bytes(bytes_tree.from_string(body)))
}

pub fn html(
  status: Int,
  title: String,
  content: String,
) -> Response(ResponseData) {
  html_for_area(False, NoAreaPortuguese, status, title, content)
}

pub type Area {
  PublicEnglish
  PublicPortuguese
  PrivatePortuguese
  NoAreaPortuguese
}

pub fn html_for(
  status_enabled: Bool,
  status: Int,
  title: String,
  content: String,
) -> Response(ResponseData) {
  html_for_area(status_enabled, PrivatePortuguese, status, title, content)
}

pub fn html_for_area(
  status_enabled: Bool,
  area: Area,
  status: Int,
  title: String,
  content: String,
) -> Response(ResponseData) {
  let #(lang, skip, nav, footer) = case area {
    PublicEnglish -> #(
      "en",
      "Skip to content",
      "Main navigation",
      "Service monitoring",
    )
    _ -> #(
      "pt-BR",
      "Pular para o conteúdo",
      "Navegação principal",
      "Monitoramento de serviços",
    )
  }
  send(
    status,
    "text/html; charset=utf-8",
    "<!doctype html><html lang="
      <> lang
      <> "><head><meta charset=utf-8><meta name=color-scheme content=dark><meta name=viewport content=\"width=device-width,initial-scale=1\"><title>"
      <> escape(title)
      <> " · Pulsebeam</title><style>"
      <> styles.css
      <> "</style>"
      <> theme.head_script
      <> "</head><body><a class='skip-link' href='#content'>"
      <> skip
      <> "</a><header class='site-header'>"
      <> "<nav class='site-nav shell' aria-label='"
      <> nav
      <> "'><a class='brand' href='/'><span class='brand-mark'>"
      <> icons.svg(icons.Pulse)
      <> "</span>Pulsebeam</a>"
      <> "<div class='site-links'>"
      <> case status_enabled {
      True ->
        "<a href='/status'"
        <> current(area == PublicEnglish || area == PublicPortuguese)
        <> ">"
        <> icons.svg(icons.Grid)
        <> "Status</a>"
      False -> ""
    }
      <> case envoy.get("PULSEBEAM_WEB_ORIGIN") {
      Ok(_) ->
        "<a href='/my'"
        <> current(area == PrivatePortuguese)
        <> ">"
        <> icons.svg(icons.Lock)
        <> "<span lang=en>My PulseBeam</span></a>"
      Error(_) -> ""
    }
      <> "</div></nav></header><main class='main-shell shell' id='content' tabindex='-1'>"
      <> content
      <> "</main><footer class='site-footer'><div class='shell'>Pulsebeam · "
      <> footer
      <> "</div></footer></body></html>",
  )
}

fn current(active: Bool) -> String {
  case active {
    True -> " aria-current='location'"
    False -> ""
  }
}

pub fn status_badge(state: String) -> String {
  badge(state, False)
}

pub fn status_badge_english(state: String) -> String {
  badge(state, True)
}

fn badge(state: String, english: Bool) -> String {
  let #(style, label, icon) = case state {
    "up" | "UP" -> #("status-up", "Up", icons.ArrowUp)
    "down" | "DOWN" -> #("status-down", "Down", icons.ArrowDown)
    "stale" -> #(
      "status-stale",
      case english {
        True -> "Stale"
        False -> "Desatualizado"
      },
      icons.Clock,
    )
    "unavailable" -> #(
      "status-stale",
      case english {
        True -> "Data unavailable"
        False -> "Erro de dados"
      },
      icons.Alert,
    )
    "paused" -> #("status-paused", "Paused", icons.Pause)
    _ -> #("status-no-data", "No data", icons.CircleMinus)
  }
  "<span class='status "
  <> style
  <> "'>"
  <> icons.svg(icon)
  <> case english || label == "Desatualizado" || label == "Erro de dados" {
    True -> "<span>"
    False -> "<span lang=en>"
  }
  <> label
  <> "</span></span>"
}

pub fn section_title(
  icon: icons.Icon,
  title: String,
  subtitle: String,
) -> String {
  "<div class='card-heading'><span class='icon-tile'>"
  <> icons.svg(icon)
  <> "</span><div><h2>"
  <> escape(title)
  <> "</h2><p>"
  <> escape(subtitle)
  <> "</p></div></div>"
}

pub fn json_response(status: Int, value: json.Json) -> Response(ResponseData) {
  send(status, "application/json; charset=utf-8", json.to_string(value))
}
