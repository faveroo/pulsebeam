import envoy
import gleam/erlang/process
import gleam/float
import gleam/http.{Get}
import gleam/http/request.{type Request}
import gleam/http/response.{type Response}
import gleam/int
import gleam/json
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/string
import gleam/time/duration
import gleam/time/timestamp.{type Timestamp}
import mist.{type Connection, type ResponseData}
import pog
import pulsebeam/cli_args
import pulsebeam/health_score
import pulsebeam/infrastructure/postgres/connection
import pulsebeam/infrastructure/postgres/health_repository
import pulsebeam/infrastructure/postgres/public_services.{
  type Check, type Detail, type HealthReader, type Page, type PublicService,
  HealthPoint,
}
import pulsebeam/repository/persistence_error.{NotFound}
import pulsebeam/service
import pulsebeam/uptime.{Last24Hours, Last30Days, Last7Days}
import pulsebeam/web/icons
import pulsebeam/web/render

pub type Extension =
  fn(Request(Connection), pog.Connection) -> Option(Response(ResponseData))

type Format {
  Html
  Json
}

pub fn main() -> Nil {
  case envoy.get("PULSEBEAM_WEB_DATABASE_URL"), env_port() {
    Ok(url), Ok(port) ->
      case connection.start(process.new_name("pulsebeam_web"), url) {
        Ok(database) -> {
          let host = result.unwrap(envoy.get("PULSEBEAM_WEB_BIND"), "127.0.0.1")
          case
            start_with(
              database,
              host,
              port,
              envoy.get("PULSEBEAM_STATUS_ENABLED") == Ok("true"),
              fn(_, _) { None },
              monthly_health,
            )
          {
            Ok(_) -> process.sleep_forever()
            Error(_) -> cli_args.fail("Could not start Pulsebeam HTTP server.")
          }
        }
        Error(_) ->
          cli_args.fail("Could not configure Pulsebeam's web database.")
      }
    _, _ ->
      cli_args.fail(
        "Set PULSEBEAM_WEB_DATABASE_URL and a valid PULSEBEAM_WEB_PORT.",
      )
  }
}

fn env_port() -> Result(Int, Nil) {
  case int.parse(result.unwrap(envoy.get("PULSEBEAM_WEB_PORT"), "8080")) {
    Ok(port) if port > 0 && port <= 65_535 -> Ok(port)
    _ -> Error(Nil)
  }
}

pub fn monthly_health(
  database: pog.Connection,
  id: service.ServiceId,
  as_of: Timestamp,
) {
  health_repository.history(database, id, as_of, 6)
  |> result.map(fn(points) {
    list.map(points, fn(point) {
      HealthPoint(health_score.label(point.month), point.score)
    })
  })
}

pub fn start(
  database: pog.Connection,
  host: String,
  port: Int,
  extension: Extension,
) {
  start_with(database, host, port, False, extension, fn(_, _, _) { Ok([]) })
}

pub fn start_with(
  database: pog.Connection,
  host: String,
  port: Int,
  status_enabled: Bool,
  extension: Extension,
  health: HealthReader,
) {
  mist.new(fn(req) { handle(req, database, status_enabled, extension, health) })
  |> mist.bind(host)
  |> mist.port(port)
  |> mist.start()
}

pub fn handle(
  req: Request(Connection),
  database: pog.Connection,
  status_enabled: Bool,
  extension: Extension,
  health: HealthReader,
) -> Response(ResponseData) {
  let path = request.path_segments(req)
  let format = case path {
    ["api", ..] -> Json
    _ -> Html
  }
  case req.method, path {
    Get, ["healthz"] ->
      case connection.ping(database) {
        Ok(_) ->
          render.json_response(
            200,
            json.object([#("status", json.string("ok"))]),
          )
        Error(_) -> problem(Json, 503, "Service unavailable")
      }
    _, ["healthz"] -> method_not_allowed(Json)
    _, ["status", ..]
    | _, ["services", ..]
    | _, ["api", "v1", "services", ..]
      if !status_enabled
    -> problem(format, 404, "Not found")
    Get, [] if status_enabled -> catalog(req, database, Html)
    Get, ["status"] | Get, ["services"] | Get, ["api", "v1", "services"] ->
      catalog(req, database, format)
    Get, ["status", id]
    | Get, ["services", id]
    | Get, ["api", "v1", "services", id]
    -> detail(req, database, format, id, health)
    _, [] if status_enabled -> method_not_allowed(Html)
    _, ["status"]
    | _, ["services"]
    | _, ["api", "v1", "services"]
    | _, ["status", _]
    | _, ["services", _]
    | _, ["api", "v1", "services", _]
    -> method_not_allowed(format)
    _, _ ->
      case extension(req, database) {
        Some(response) -> response
        None -> problem(format, 404, "Not found")
      }
  }
}

fn method_not_allowed(format: Format) -> Response(ResponseData) {
  problem(format, 405, "Method not allowed")
  |> response.set_header("allow", "GET")
}

fn parameter(
  req: Request(Connection),
  key: String,
  default: String,
) -> Result(String, Nil) {
  use params <- result.try(request.get_query(req))
  case list.filter(params, fn(pair) { pair.0 == key }) {
    [] -> Ok(default)
    [pair] -> Ok(pair.1)
    _ -> Error(Nil)
  }
}

fn catalog(req: Request(Connection), database: pog.Connection, format: Format) {
  case parameter(req, "page", "1") |> result.try(int.parse) {
    Ok(page) if page > 0 && page <= 500 ->
      case public_services.catalog(database, page, timestamp.system_time()) {
        Ok(result) ->
          case format {
            Html -> catalog_html(result, page)
            Json -> catalog_json(result, page)
          }
        Error(_) -> problem(format, 503, "Service unavailable")
      }
    _ -> problem(format, 400, "Invalid page")
  }
}

fn detail(req, database, format, raw_id, health) {
  let parsed = case parameter(req, "period", "24h") {
    Ok("24h") -> Ok(#("24h", Last24Hours))
    Ok("7d") -> Ok(#("7d", Last7Days))
    Ok("30d") -> Ok(#("30d", Last30Days))
    _ -> Error(Nil)
  }
  case service.service_id_from_string(raw_id), parsed {
    Ok(id), Ok(#(label, period)) ->
      case
        public_services.detail(
          database,
          id,
          period,
          timestamp.system_time(),
          health,
        )
      {
        Ok(result) ->
          case format {
            Html -> detail_html(result, label)
            Json -> detail_json(result, label)
          }
        Error(NotFound) -> problem(format, 404, "Not found")
        Error(_) -> problem(format, 503, "Service unavailable")
      }
    Error(_), _ -> problem(format, 404, "Not found")
    _, Error(_) -> problem(format, 400, "Invalid period")
  }
}

fn problem(format: Format, status: Int, message: String) {
  case format {
    Html ->
      render.html_for_area(
        False,
        render.PublicEnglish,
        status,
        message,
        "<h1>"
          <> render.escape(message)
          <> "</h1><p><a href='/'>Back to home</a></p>",
      )
    Json ->
      render.json_response(
        status,
        json.object([#("error", json.string(message))]),
      )
  }
}

fn status(entry: PublicService) {
  case entry.enabled, entry.stale, entry.latest {
    False, _, _ -> "paused"
    _, True, Some(_) -> "stale"
    _, False, Some("up") -> "up"
    _, False, Some("down") -> "down"
    _, _, _ -> "unknown"
  }
}

fn service_json(entry: PublicService) -> json.Json {
  json.object([
    #("id", json.string(entry.id)),
    #("name", json.string(entry.name)),
    #("enabled", json.bool(entry.enabled)),
    #(
      "status",
      json.string(case status(entry) {
        "stale" -> "unknown"
        other -> other
      }),
    ),
    #(
      "freshness",
      json.string(case status(entry) {
        "paused" -> "paused"
        "stale" -> "stale"
        "unknown" -> "no_data"
        _ -> "fresh"
      }),
    ),
    #("last_observed_status", json.nullable(entry.latest, json.string)),
    #(
      "last_checked_at",
      json.nullable(entry.last_checked_at, fn(at) { json.string(utc(at)) }),
    ),
  ])
}

fn catalog_json(catalog: Page, page: Int) {
  let next = case catalog.more {
    True -> json.int(page + 1)
    False -> json.null()
  }
  render.json_response(
    200,
    json.object([
      #("services", json.array(catalog.services, service_json)),
      #("page", json.int(page)),
      #("next_page", next),
    ]),
  )
}

fn catalog_priority(entry: PublicService) -> Int {
  case status(entry) {
    "down" -> 0
    "stale" -> 1
    "unknown" -> 2
    "up" -> 3
    _ -> 4
  }
}

fn stale_context(entry: PublicService) -> String {
  case status(entry), entry.latest {
    "stale", Some("up") -> " · Last result: Up"
    "stale", Some("down") -> " · Last result: Down"
    _, _ -> ""
  }
}

fn catalog_html(catalog: Page, page: Int) {
  let ordered =
    list.sort(catalog.services, fn(a, b) {
      int.compare(catalog_priority(a), catalog_priority(b))
    })
  let rows =
    list.map(ordered, fn(entry) {
      let last = case entry.last_checked_at {
        Some(at) ->
          "Checked " <> friendly_utc(at) <> " UTC" <> stale_context(entry)
        None -> "No observations yet"
      }
      "<li><a class='service-card' href='/status/"
      <> render.escape(entry.id)
      <> "'>"
      <> "<span class='icon-tile'>"
      <> icons.svg(icons.Server)
      <> "</span>"
      <> "<span><span class='service-name'>"
      <> render.escape(entry.name)
      <> "</span><small>"
      <> last
      <> "</small></span>"
      <> "<span class='service-aside'>"
      <> render.status_badge_english(status(entry))
      <> icons.svg(icons.ArrowRight)
      <> "</span></a></li>"
    })
    |> string.concat

  let previous = case page > 1 {
    True ->
      "<a class='button' rel='prev' href='?page="
      <> int.to_string(page - 1)
      <> "'>"
      <> icons.svg(icons.ArrowLeft)
      <> "Previous page</a>"
    False -> ""
  }
  let next = case catalog.more {
    True ->
      "<a class='button' rel='next' href='?page="
      <> int.to_string(page + 1)
      <> "'>Next page"
      <> icons.svg(icons.ArrowRight)
      <> "</a>"
    False -> ""
  }
  let listing = case catalog.services {
    [] ->
      "<section class='card'><p class='empty'>No public services on this page.</p></section>"
    _ -> "<ul class='card-grid'>" <> rows <> "</ul>"
  }
  let summaries =
    list.map(["down", "stale", "unknown", "up", "paused"], fn(state) {
      let total =
        list.count(catalog.services, fn(service) { status(service) == state })
      "<div>"
      <> render.status_badge_english(state)
      <> "<strong>"
      <> int.to_string(total)
      <> "</strong></div>"
    })
    |> string.concat
  render.html_for_area(
    True,
    render.PublicEnglish,
    200,
    "Status",
    "<header class='page-intro'><div><p class='eyebrow'>"
      <> icons.svg(icons.Grid)
      <> "Public monitoring</p>"
      <> "<h1>Service status</h1><p class='lead'>Availability and response times for operator-approved services.</p></div></header>"
      <> "<h2 id='catalog-title'>Services on this page</h2><p class='muted catalog-order'>Failures, stale and missing observations appear first on each page.</p><div class='catalog-summary' aria-labelledby='catalog-title'>"
      <> summaries
      <> "</div>"
      <> listing
      <> "<nav class='pager' aria-label='Catalogue pages'>"
      <> previous
      <> next
      <> "</nav>",
  )
}

fn utc(value: Timestamp) -> String {
  timestamp.to_rfc3339(value, duration.seconds(0))
}

fn uptime_value(report: Detail) -> Option(Float) {
  case report.metrics.uptime {
    uptime.Available(value) -> Some(value)
    uptime.NotAvailable -> None
  }
}

fn observation_json(check: Check) -> json.Json {
  json.object([
    #("checked_at", json.string(utc(check.checked_at))),
    #("status", json.string(check.status)),
    #("http_status", json.nullable(check.http_status, json.int)),
    #("latency_ms", json.nullable(check.latency_ms, json.int)),
  ])
}

fn detail_json(report: Detail, period: String) {
  render.json_response(
    200,
    json.object([
      #("service", service_json(report.service)),
      #("period", json.string(period)),
      #("from", json.string(utc(report.metrics.from))),
      #("as_of", json.string(utc(report.metrics.as_of))),
      #("uptime", json.nullable(uptime_value(report), json.float)),
      #(
        "average_latency_ms",
        json.nullable(report.metrics.average_latency_ms, json.float),
      ),
      #("total_checks", json.int(report.metrics.total_checks)),
      #("latency_samples", json.int(report.metrics.latency_samples)),
      #("history", json.array(report.recent, observation_json)),
      #(
        "health_score_history",
        json.array(report.health, fn(point) {
          json.object([
            #("month", json.string(point.month)),
            #("score", json.nullable(point.score, json.float)),
          ])
        }),
      ),
    ]),
  )
}

fn units(value: Option(Float), unit: String) -> String {
  case value {
    None -> "N/A"
    Some(value) ->
      float.to_string(int.to_float(float.round(value *. 100.0)) /. 100.0)
      <> unit
  }
}

fn number(value: Option(Int)) -> String {
  case value {
    None -> "N/A"
    Some(value) -> int.to_string(value)
  }
}

fn friendly_utc(at: Timestamp) -> String {
  string.slice(utc(at), 0, 19) |> string.replace("T", " ")
}

fn observation_html(check: Check) -> String {
  "<tr><td><time datetime='"
  <> render.escape(utc(check.checked_at))
  <> "'>"
  <> render.escape(friendly_utc(check.checked_at))
  <> "</time></td><td>"
  <> render.status_badge_english(check.status)
  <> "</td><td class='num'>"
  <> number(check.http_status)
  <> "</td><td class='num'>"
  <> number(check.latency_ms)
  <> "</td></tr>"
}

fn metric_card(
  icon: icons.Icon,
  label: String,
  value: String,
  foot: String,
) -> String {
  "<div class='card metric-card'><span class='metric-label'>"
  <> icons.svg(icon)
  <> render.escape(label)
  <> "</span><strong class='metric-value'>"
  <> render.escape(value)
  <> "</strong><p class='metric-foot'>"
  <> render.escape(foot)
  <> "</p></div>"
}

fn period_link(value: String, current: String) -> String {
  let attr = case value == current {
    True -> " aria-current='page'"
    False -> ""
  }
  "<a href='?period=" <> value <> "'" <> attr <> ">" <> value <> "</a>"
}

fn detail_html(report: Detail, period: String) {
  let last_checked = case report.service.last_checked_at {
    Some(at) ->
      "<small>Last checked "
      <> render.escape(friendly_utc(at))
      <> " UTC"
      <> stale_context(report.service)
      <> "</small>"
    None -> "<small>No observations yet</small>"
  }
  let history = case report.recent {
    [] -> "<p class='empty'>No stored observations in this period.</p>"
    _ ->
      "<div class='table-wrap' tabindex='0' role='region' aria-label='Recent checks'><table><caption>Latest checks in this period (up to 100)</caption><thead><tr><th scope=col>Checked at (UTC)</th><th scope=col>Status</th><th scope=col>HTTP</th><th scope=col>Latency (ms)</th></tr></thead><tbody>"
      <> string.join(list.map(report.recent, observation_html), "")
      <> "</tbody></table></div>"
  }
  let health = case report.health {
    [] -> ""
    points -> {
      let rows =
        list.map(points, fn(point) {
          "<tr><th scope=row>"
          <> render.escape(point.month)
          <> "</th><td class='num'>"
          <> units(point.score, "")
          <> "</td></tr>"
        })
        |> string.join("")
      "<section class='card'>"
      <> render.section_title(
        icons.Activity,
        "Health Score",
        "Completed calendar months",
      )
      <> health_chart(points)
      <> "<table><caption>Monthly values</caption><thead><tr><th scope=col>Month</th><th scope=col>Score</th></tr></thead><tbody>"
      <> rows
      <> "</tbody></table></section>"
    }
  }
  let community = case envoy.get("PULSEBEAM_WEB_ORIGIN") {
    Ok(_) ->
      "<p><a class='button' href='/status/"
      <> render.escape(report.service.id)
      <> "/incidents'>"
      <> icons.svg(icons.Message)
      <> "Incidents and following options</a></p>"
    Error(_) -> ""
  }
  render.html_for_area(
    True,
    render.PublicEnglish,
    200,
    report.service.name,
    "<a class='backlink' href='/status'>"
      <> icons.svg(icons.ArrowLeft)
      <> "Status</a>"
      <> "<header class='page-intro'><div><p class='eyebrow'>"
      <> icons.svg(icons.Server)
      <> "Service overview</p><h1>"
      <> render.escape(report.service.name)
      <> "</h1><div class='service-meta'>"
      <> render.status_badge_english(status(report.service))
      <> last_checked
      <> "</div></div><nav class='segmented' aria-label='Metrics period'>"
      <> period_link("24h", period)
      <> period_link("7d", period)
      <> period_link("30d", period)
      <> "</nav></header>"
      <> "<div class='metric-grid' aria-label='Service metrics'>"
      <> metric_card(
      icons.Pulse,
      "Uptime",
      units(uptime_value(report), "%"),
      "Share of checks marked up",
    )
      <> metric_card(
      icons.Gauge,
      "Average latency",
      units(report.metrics.average_latency_ms, " ms"),
      int.to_string(report.metrics.latency_samples) <> " measured responses",
    )
      <> metric_card(
      icons.Clock,
      "Total checks",
      int.to_string(report.metrics.total_checks),
      "In the selected period",
    )
      <> "</div><div class='detail-columns'><section class='card'>"
      <> render.section_title(
      icons.Clock,
      "Recent history",
      "Technical monitoring observations",
    )
      <> history
      <> "</section>"
      <> health
      <> "</div>"
      <> community,
  )
}

fn health_chart(points: List(public_services.HealthPoint)) -> String {
  let bars =
    list.index_map(points, fn(point, index) {
      let x = 12 + index * 64
      let label = render.escape(point.month)
      let x_label = int.to_string(x + 20)
      let bar = case point.score {
        Some(score) -> {
          let height = score |> float.round |> int.clamp(0, 100)
          "<rect class='health-bar' x='"
          <> int.to_string(x)
          <> "' y='"
          <> int.to_string(108 - height)
          <> "' width='40' height='"
          <> int.to_string(height)
          <> "' fill='#087b6d'><title>"
          <> label
          <> ": "
          <> float.to_string(score)
          <> "</title></rect>"
        }
        None ->
          "<text x='"
          <> x_label
          <> "' y='98' text-anchor='middle' font-size='12'>N/A</text>"
      }
      bar
      <> "<text x='"
      <> x_label
      <> "' y='129' text-anchor='middle' font-size='10'>"
      <> label
      <> "</text>"
    })
    |> string.concat
  let width = int.to_string(12 + list.length(points) * 64)
  "<figure><svg role='img' aria-label='Monthly Health Score, 0 to 100' class='health-chart' width='100%' viewBox='0 0 "
  <> width
  <> " 140'><path d='M0 108H"
  <> width
  <> "' stroke='#435b67'/>"
  <> bars
  <> "</svg><figcaption>Monthly Health Score (0–100). N/A means insufficient evidence.</figcaption></figure>"
}
