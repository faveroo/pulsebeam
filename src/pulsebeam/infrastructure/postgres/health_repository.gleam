import gleam/dynamic/decode
import gleam/list
import gleam/time/timestamp.{type Timestamp}
import pog
import pulsebeam/health_score.{type Month, type Point}
import pulsebeam/repository/persistence_error.{
  type PersistenceError, ConnectionFailed, InvalidPersistedData, QueryFailed,
}
import pulsebeam/service.{type ServiceId}

fn decoder() -> decode.Decoder(#(Int, Int, Int, Int, Int)) {
  use checks <- decode.field(0, decode.int)
  use up <- decode.field(1, decode.int)
  use days <- decode.field(2, decode.int)
  use samples <- decode.field(3, decode.int)
  use sum_ms <- decode.field(4, decode.int)
  decode.success(#(checks, up, days, samples, sum_ms))
}

pub fn for_month(
  database: pog.Connection,
  id: ServiceId,
  month: Month,
) -> Result(Point, PersistenceError) {
  let #(from, until) = health_score.bounds(month)
  let statement =
    pog.query(
      "
      SELECT COUNT(*), COUNT(*) FILTER (WHERE status = 'up'),
        COUNT(DISTINCT (checked_at AT TIME ZONE 'UTC')::date),
        COUNT(latency_ms) FILTER (WHERE http_status IS NOT NULL),
        COALESCE(SUM(latency_ms) FILTER (WHERE http_status IS NOT NULL), 0)
      FROM service_checks
      WHERE service_id = $1::uuid
        AND checked_at >= $2::timestamptz AND checked_at < $3::timestamptz
      ",
    )
    |> pog.parameter(pog.text(service.service_id_to_string(id)))
    |> pog.parameter(pog.timestamp(from))
    |> pog.parameter(pog.timestamp(until))
    |> pog.returning(decoder())

  case pog.execute(statement, database) {
    Ok(pog.Returned(rows: [#(checks, up, days, samples, sum_ms)], ..)) ->
      Ok(health_score.calculate(month, checks, up, days, samples, sum_ms))
    Ok(_) | Error(pog.UnexpectedResultType(_)) -> Error(InvalidPersistedData)
    Error(pog.ConnectionUnavailable) -> Error(ConnectionFailed)
    Error(_) -> Error(QueryFailed)
  }
}

pub fn history(
  database: pog.Connection,
  id: ServiceId,
  as_of: Timestamp,
  count: Int,
) -> Result(List(Point), PersistenceError) {
  health_score.closed_months(as_of, count)
  |> list.try_map(fn(month) { for_month(database, id, month) })
}
