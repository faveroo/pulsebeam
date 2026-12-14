import gleam/dynamic/decode
import gleam/time/timestamp.{type Timestamp}
import pog
import pulsebeam/metrics.{type Summary}
import pulsebeam/repository/persistence_error.{
  type PersistenceError, ConnectionFailed, InvalidPersistedData, QueryFailed,
}
import pulsebeam/service.{type ServiceId}
import pulsebeam/uptime.{type UptimePeriod}

type Counts {
  Counts(checks: Int, up: Int, samples: Int, sum_ms: Int, covers_start: Bool)
}

fn decoder() -> decode.Decoder(Counts) {
  use checks <- decode.field(0, decode.int)
  use up <- decode.field(1, decode.int)
  use samples <- decode.field(2, decode.int)
  use sum_ms <- decode.field(3, decode.int)
  use covers_start <- decode.field(4, decode.bool)
  decode.success(Counts(checks, up, samples, sum_ms, covers_start))
}

/// Aggregate one service in SQL; the caller never loads the raw history.
/// Coverage uses the same start-boundary rule as the existing uptime module.
pub fn summarize(
  database: pog.Connection,
  id: ServiceId,
  period: UptimePeriod,
  as_of: Timestamp,
) -> Result(Summary, PersistenceError) {
  let from = uptime.period_start(as_of, period)
  let query =
    pog.query(
      "
      SELECT
        COUNT(*),
        COUNT(*) FILTER (WHERE status = 'up'),
        COUNT(latency_ms) FILTER (WHERE http_status IS NOT NULL),
        COALESCE(SUM(latency_ms) FILTER (WHERE http_status IS NOT NULL), 0),
        EXISTS (
          SELECT 1 FROM service_checks AS previous
          WHERE previous.service_id = $1::uuid
            AND previous.checked_at <= $2::timestamptz
        )
      FROM service_checks
      WHERE service_id = $1::uuid
        AND checked_at >= $2::timestamptz
        AND checked_at <= $3::timestamptz
      ",
    )
    |> pog.parameter(pog.text(service.service_id_to_string(id)))
    |> pog.parameter(pog.timestamp(from))
    |> pog.parameter(pog.timestamp(as_of))
    |> pog.returning(decoder())

  case pog.execute(query, database) {
    Ok(pog.Returned(rows: [counts], ..)) ->
      Ok(metrics.summarize(
        from,
        as_of,
        counts.checks,
        counts.up,
        counts.samples,
        counts.sum_ms,
        counts.covers_start,
      ))
    Ok(_) | Error(pog.UnexpectedResultType(_)) -> Error(InvalidPersistedData)
    Error(pog.ConnectionUnavailable) -> Error(ConnectionFailed)
    Error(_) -> Error(QueryFailed)
  }
}
