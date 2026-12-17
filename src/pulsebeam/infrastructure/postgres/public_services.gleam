import gleam/dynamic/decode
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/time/timestamp.{type Timestamp}
import pog
import pulsebeam/infrastructure/postgres/metrics_repository
import pulsebeam/metrics
import pulsebeam/monitor_freshness
import pulsebeam/repository/persistence_error.{
  type PersistenceError, ConnectionFailed, InvalidPersistedData, NotFound,
  QueryFailed,
}
import pulsebeam/service.{type ServiceId}
import pulsebeam/uptime.{type UptimePeriod}

/// Public projection: no URL, request configuration, credentials, or owner.
pub type PublicService {
  PublicService(
    id: String,
    name: String,
    enabled: Bool,
    latest: Option(String),
    last_checked_at: Option(Timestamp),
    stale: Bool,
  )
}

pub type Check {
  Check(
    checked_at: Timestamp,
    status: String,
    http_status: Option(Int),
    latency_ms: Option(Int),
  )
}

pub type HealthPoint {
  HealthPoint(month: String, score: Option(Float))
}

pub type HealthReader =
  fn(pog.Connection, ServiceId, Timestamp) ->
    Result(List(HealthPoint), PersistenceError)

pub type Detail {
  Detail(
    service: PublicService,
    metrics: metrics.Summary,
    recent: List(Check),
    health: List(HealthPoint),
  )
}

pub type Page {
  Page(services: List(PublicService), more: Bool)
}

pub const page_size = 30

pub const history_limit = 100

const service_projection =
  "
    SELECT s.id::text, s.name, s.enabled, checked.status,
      (EXTRACT(EPOCH FROM checked.checked_at) * 1000000)::bigint, s.interval_seconds
    FROM services AS s
    LEFT JOIN LATERAL (
      SELECT sc.status, sc.checked_at FROM service_checks AS sc
      WHERE sc.service_id = s.id AND sc.checked_at <= $1::timestamptz
      ORDER BY sc.checked_at DESC, sc.id DESC LIMIT 1
    ) AS checked ON TRUE
    WHERE s.visibility = 'community'
"

fn service_decoder(as_of: Timestamp) -> decode.Decoder(PublicService) {
  use id <- decode.field(0, decode.string)
  use name <- decode.field(1, decode.string)
  use enabled <- decode.field(2, decode.bool)
  use latest <- decode.field(3, decode.optional(decode.string))
  use last_checked_at <- decode.field(
    4,
    decode.optional(pog.timestamp_decoder()),
  )
  use interval_seconds <- decode.field(5, decode.int)
  let stale = case last_checked_at {
    Some(at) -> monitor_freshness.is_stale(interval_seconds, at, as_of)
    None -> False
  }
  decode.success(PublicService(
    id,
    name,
    enabled,
    latest,
    last_checked_at,
    stale,
  ))
}

fn check_decoder() -> decode.Decoder(Check) {
  use checked_at <- decode.field(0, pog.timestamp_decoder())
  use status <- decode.field(1, decode.string)
  use http_status <- decode.field(2, decode.optional(decode.int))
  use latency_ms <- decode.field(3, decode.optional(decode.int))
  decode.success(Check(checked_at, status, http_status, latency_ms))
}

fn query_error(error: pog.QueryError) -> PersistenceError {
  case error {
    pog.ConnectionUnavailable -> ConnectionFailed
    pog.UnexpectedResultType(_) -> InvalidPersistedData
    _ -> QueryFailed
  }
}

pub fn catalog(
  database: pog.Connection,
  page: Int,
  as_of: Timestamp,
) -> Result(Page, PersistenceError) {
  case page > 0 && page <= 500 {
    False -> Error(QueryFailed)
    True ->
      pog.query(
        service_projection <> " ORDER BY lower(s.name), s.id LIMIT $2 OFFSET $3",
      )
      |> pog.parameter(pog.timestamp(as_of))
      |> pog.parameter(pog.int(page_size + 1))
      |> pog.parameter(pog.int({ page - 1 } * page_size))
      |> pog.returning(service_decoder(as_of))
      |> pog.execute(database)
      |> result.map(fn(returned) {
        Page(
          list.take(returned.rows, page_size),
          list.length(returned.rows) > page_size && page < 500,
        )
      })
      |> result.map_error(query_error)
  }
}

fn public_service(
  database: pog.Connection,
  id: ServiceId,
  as_of: Timestamp,
) -> Result(PublicService, PersistenceError) {
  let query =
    pog.query(service_projection <> " AND s.id = $2::uuid")
    |> pog.parameter(pog.timestamp(as_of))
    |> pog.parameter(pog.text(service.service_id_to_string(id)))
    |> pog.returning(service_decoder(as_of))

  case pog.execute(query, database) {
    Ok(pog.Returned(rows: [entry], ..)) -> Ok(entry)
    Ok(pog.Returned(rows: [], ..)) -> Error(NotFound)
    Ok(_) -> Error(InvalidPersistedData)
    Error(error) -> Error(query_error(error))
  }
}

fn checks(database: pog.Connection, id: ServiceId, summary: metrics.Summary) {
  pog.query(
    "
    SELECT (EXTRACT(EPOCH FROM sc.checked_at) * 1000000)::bigint,
      sc.status, sc.http_status, sc.latency_ms
    FROM service_checks sc
    JOIN services s ON s.id = sc.service_id
    WHERE s.visibility = 'community' AND sc.service_id = $1::uuid
      AND sc.checked_at >= $2::timestamptz AND sc.checked_at <= $3::timestamptz
    ORDER BY sc.checked_at DESC, sc.id DESC LIMIT $4
  ",
  )
  |> pog.parameter(pog.text(service.service_id_to_string(id)))
  |> pog.parameter(pog.timestamp(summary.from))
  |> pog.parameter(pog.timestamp(summary.as_of))
  |> pog.parameter(pog.int(history_limit))
  |> pog.returning(check_decoder())
  |> pog.execute(database)
  |> result.map(fn(rows) { rows.rows })
  |> result.map_error(query_error)
}

pub fn detail(
  database: pog.Connection,
  id: ServiceId,
  period: UptimePeriod,
  as_of: Timestamp,
  health: HealthReader,
) -> Result(Detail, PersistenceError) {
  let response =
    pog.transaction(database, fn(transaction) {
      // Bind the public visibility check, aggregate and history to one snapshot.
      use _ <- result.try(
        pog.query("SET TRANSACTION ISOLATION LEVEL REPEATABLE READ, READ ONLY")
        |> pog.execute(transaction)
        |> result.map_error(query_error),
      )
      use service <- result.try(public_service(transaction, id, as_of))
      use summary <- result.try(metrics_repository.summarize(
        transaction,
        id,
        period,
        as_of,
      ))
      use recent <- result.try(checks(transaction, id, summary))
      use health_history <- result.try(health(transaction, id, as_of))
      Ok(Detail(service, summary, recent, health_history))
    })
  case response {
    Ok(report) -> Ok(report)
    Error(pog.TransactionRolledBack(error)) -> Error(error)
    Error(pog.TransactionQueryError(error)) -> Error(query_error(error))
  }
}
