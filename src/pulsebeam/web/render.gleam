import envoy
import gleam/bytes_tree
import gleam/http/response.{type Response}
import gleam/json
import gleam/string
import mist.{type ResponseData}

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
  |> response.set_header("referrer-policy", "no-referrer")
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
      <> css
      <> "</style></head><body><header><nav aria-label=\"Main navigation\"><a href=\"/\">Pulsebeam</a><a href=\"/services\">Community</a>"
      <> case envoy.get("PULSEBEAM_WEB_ORIGIN") {
      Ok(_) -> "<a href='/my'>My PulseBeam</a>"
      Error(_) -> ""
    }
      <> "</nav></header><main>"
      <> content
      <> "</main><footer>Pulsebeam · service observations</footer></body></html>",
  )
}

pub fn json_response(status: Int, value: json.Json) -> Response(ResponseData) {
  send(status, "application/json; charset=utf-8", json.to_string(value))
}

const css =
  "body{margin:0;color:#182931;background:#f7f9fa;font:1rem/1.5 system-ui,sans-serif}header{background:#102a35;color:#fff}nav,main,footer{max-width:60rem;margin:auto;padding:1rem}nav{display:flex;gap:1.25rem}nav a{color:#fff;text-decoration:none}a{color:#095b74}a:focus-visible{outline:3px solid #ba5700;outline-offset:3px}h1{line-height:1.1;font-size:clamp(2rem,5vw,3rem)}li+li{margin-top:.6rem}section{background:#fff;border:1px solid #c7d2d8;border-radius:.6rem;padding:1rem;margin:1rem 0;overflow:auto}table{width:100%;border-collapse:collapse}caption{text-align:left;font-weight:600;padding:.5rem 0}th,td{padding:.5rem .6rem;text-align:left;border-bottom:1px solid #d9e0e4;white-space:nowrap}dt{font-weight:600}dd{margin:0 0 .55rem}small{color:#435b67}footer{color:#435b67}"
