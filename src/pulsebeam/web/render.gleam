import envoy
import gleam/bytes_tree
import gleam/http/response.{type Response}
import gleam/json
import gleam/string
import mist.{type ResponseData}
import pulsebeam/web/icons
import pulsebeam/web/styles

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
    "default-src 'none'; style-src 'unsafe-inline'; base-uri 'none'; frame-ancestors 'none'; form-action 'self'",
  )
  |> response.set_body(mist.Bytes(bytes_tree.from_string(body)))
}

pub fn html(
  status: Int,
  title: String,
  content: String,
) -> Response(ResponseData) {
  send(
    status,
    "text/html; charset=utf-8",
    "<!doctype html><html lang=pt-BR><head><meta charset=utf-8><meta name=viewport content=\"width=device-width,initial-scale=1\"><title>"
      <> escape(title)
      <> " · Pulsebeam</title><style>"
      <> styles.css
      <> "</style></head><body><a class='skip-link' href='#content'>Pular para o conteúdo</a><header class='site-header'>"
      <> "<nav class='site-nav shell' aria-label='Main navigation'><a class='brand' href='/'><span class='brand-mark'>"
      <> icons.svg(icons.Pulse)
      <> "</span>Pulsebeam</a><div class='site-links'><a href='/services'>"
      <> icons.svg(icons.Grid)
      <> "Community</a>"
      <> case envoy.get("PULSEBEAM_WEB_ORIGIN") {
      Ok(_) -> "<a href='/my'>" <> icons.svg(icons.Lock) <> "My PulseBeam</a>"
      Error(_) -> ""
    }
      <> "</div></nav></header><main class='main-shell shell' id='content' tabindex='-1'>"
      <> content
      <> "</main><footer class='site-footer'><div class='shell'>Pulsebeam · Service monitoring</div></footer></body></html>",
  )
}

pub fn status_badge(state: String) -> String {
  let #(style, label) = case state {
    "up" | "UP" -> #("status-up", "Up")
    "down" | "DOWN" -> #("status-down", "Down")
    "paused" -> #("status-paused", "Paused")
    _ -> #("", "No data")
  }
  "<span class='status " <> style <> "'>" <> label <> "</span>"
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
