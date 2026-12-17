import gleam/dynamic/decode
import gleam/list
import gleam/option.{type Option}
import gleam/result
import gleam/time/timestamp.{type Timestamp}
import pog
import pulsebeam/repository/persistence_error.{
  type PersistenceError, Conflict, ConnectionFailed, InvalidPersistedData,
  NotFound, QueryFailed,
}
import pulsebeam/service.{type ServiceId}

pub type Incident {
  Incident(id: Int, started_at: Timestamp, recovered_at: Option(Timestamp))
}

pub type AlertPhase {
  BecameUnavailable
  Recovered
}

pub type Alert {
  Alert(
    id: Int,
    incident_id: Int,
    service_id: ServiceId,
    service_name: String,
    phase: AlertPhase,
    occurred_at: Timestamp,
    read_at: Option(Timestamp),
  )
}

pub type Favorite {
  Favorite(service_id: ServiceId, service_name: String)
}

fn id_param(id: ServiceId) -> pog.Value {
  pog.text(service.service_id_to_string(id))
}

fn service_id_decoder() -> decode.Decoder(ServiceId) {
  use value <- decode.then(decode.string)
  case service.service_id_from_string(value) {
    Ok(id) -> decode.success(id)
    Error(_) -> decode.failure(invalid_service_placeholder(), "UUID")
  }
}

// Failed decoders require a placeholder; it is never returned as a valid value.
fn invalid_service_placeholder() -> ServiceId {
  let assert Ok(id) =
    service.service_id_from_string("00000000-0000-4000-8000-000000000000")
  id
}

fn incident_decoder() -> decode.Decoder(Incident) {
  use id <- decode.field(0, decode.int)
  use started_at <- decode.field(1, pog.timestamp_decoder())
  use recovered_at <- decode.field(2, decode.optional(pog.timestamp_decoder()))
  decode.success(Incident(id, started_at, recovered_at))
}

fn phase_decoder() -> decode.Decoder(AlertPhase) {
  use phase <- decode.then(decode.string)
  case phase {
    "down" -> decode.success(BecameUnavailable)
    "recovered" -> decode.success(Recovered)
    _ -> decode.failure(BecameUnavailable, "incident alert phase")
  }
}

fn alert_decoder() -> decode.Decoder(Alert) {
  use id <- decode.field(0, decode.int)
  use incident_id <- decode.field(1, decode.int)
  use service_id <- decode.field(2, service_id_decoder())
  use service_name <- decode.field(3, decode.string)
  use phase <- decode.field(4, phase_decoder())
  use occurred_at <- decode.field(5, pog.timestamp_decoder())
  use read_at <- decode.field(6, decode.optional(pog.timestamp_decoder()))
  decode.success(Alert(
    id,
    incident_id,
    service_id,
    service_name,
    phase,
    occurred_at,
    read_at,
  ))
}

fn favorite_decoder() -> decode.Decoder(Favorite) {
  use id <- decode.field(0, service_id_decoder())
  use name <- decode.field(1, decode.string)
  decode.success(Favorite(id, name))
}

fn error_to_persistence(error: pog.QueryError) -> PersistenceError {
  case error {
    pog.ConnectionUnavailable -> ConnectionFailed
    pog.UnexpectedResultType(_) -> InvalidPersistedData
    _ -> QueryFailed
  }
}

pub fn public_incidents(
  database: pog.Connection,
  service_id: ServiceId,
) -> Result(List(Incident), PersistenceError) {
  pog.query(
    "
    SELECT i.id,
      (EXTRACT(EPOCH FROM i.started_at) * 1000000)::bigint,
      (EXTRACT(EPOCH FROM i.recovered_at) * 1000000)::bigint
    FROM incidents i
    JOIN services s ON s.id = i.service_id AND s.visibility = 'community'
    WHERE s.id = $1::uuid
    ORDER BY i.started_at DESC, i.id DESC
    LIMIT 50
  ",
  )
  |> pog.parameter(id_param(service_id))
  |> pog.returning(incident_decoder())
  |> pog.execute(database)
  |> result.map(fn(response) { response.rows })
  |> result.map_error(error_to_persistence)
}

pub fn favorite(
  database: pog.Connection,
  user_id: String,
  service_id: ServiceId,
) -> Result(Nil, PersistenceError) {
  // Return whether a publicly visible target existed, even when the favorite
  // already existed and therefore did not need an insert.
  let query =
    pog.query(
      "
    WITH target AS (
      SELECT id FROM services
      WHERE id = $2::uuid AND visibility = 'community'
      FOR SHARE
    ), added AS (
      INSERT INTO service_favorites (user_id, service_id)
      SELECT $1::uuid, id FROM target
      ON CONFLICT (user_id, service_id) DO NOTHING
    )
    SELECT EXISTS (SELECT 1 FROM target)
    ",
    )
    |> pog.parameter(pog.text(user_id))
    |> pog.parameter(id_param(service_id))
    |> pog.returning(decode.at([0], decode.bool))

  case pog.execute(query, database) {
    Ok(pog.Returned(rows: [True], ..)) -> Ok(Nil)
    Ok(pog.Returned(rows: [False], ..)) -> Error(NotFound)
    Ok(_) -> Error(InvalidPersistedData)
    Error(pog.ConstraintViolated(_, "pulsebeam_favorite_limit", _)) ->
      Error(Conflict)
    Error(error) -> Error(error_to_persistence(error))
  }
}

pub fn unfavorite(
  database: pog.Connection,
  user_id: String,
  service_id: ServiceId,
) -> Result(Nil, PersistenceError) {
  pog.query(
    "DELETE FROM service_favorites WHERE user_id = $1::uuid AND service_id = $2::uuid",
  )
  |> pog.parameter(pog.text(user_id))
  |> pog.parameter(id_param(service_id))
  |> pog.execute(database)
  |> result.map(fn(_) { Nil })
  |> result.map_error(error_to_persistence)
}

pub fn favorites(
  database: pog.Connection,
  user_id: String,
) -> Result(List(Favorite), PersistenceError) {
  pog.query(
    "
    SELECT f.service_id::text, s.name
    FROM service_favorites f
    JOIN services s ON s.id = f.service_id AND s.visibility = 'community'
    WHERE f.user_id = $1::uuid
    ORDER BY s.name, s.id LIMIT 100
  ",
  )
  |> pog.parameter(pog.text(user_id))
  |> pog.returning(favorite_decoder())
  |> pog.execute(database)
  |> result.map(fn(response) { response.rows })
  |> result.map_error(error_to_persistence)
}

pub fn alerts(
  database: pog.Connection,
  user_id: String,
) -> Result(List(Alert), PersistenceError) {
  pog.query(
    "
    SELECT a.id, i.id, i.service_id::text, s.name, a.phase,
      (EXTRACT(EPOCH FROM a.occurred_at) * 1000000)::bigint,
      (EXTRACT(EPOCH FROM a.read_at) * 1000000)::bigint
    FROM incident_alerts a
    JOIN incidents i ON i.id = a.incident_id
    JOIN services s ON s.id = i.service_id AND s.visibility = 'community'
    WHERE a.user_id = $1::uuid
    ORDER BY a.occurred_at DESC, a.id DESC
    LIMIT 50
  ",
  )
  |> pog.parameter(pog.text(user_id))
  |> pog.returning(alert_decoder())
  |> pog.execute(database)
  |> result.map(fn(response) { response.rows })
  |> result.map_error(error_to_persistence)
}

pub fn mark_read(
  database: pog.Connection,
  user_id: String,
  alert_id: Int,
) -> Result(Nil, PersistenceError) {
  let query =
    pog.query(
      "
      UPDATE incident_alerts a
      SET read_at = COALESCE(a.read_at, statement_timestamp())
      FROM incidents i
      JOIN services s ON s.id = i.service_id AND s.visibility = 'community'
      WHERE a.user_id = $1::uuid AND a.id = $2 AND i.id = a.incident_id
      RETURNING a.id
    ",
    )
    |> pog.parameter(pog.text(user_id))
    |> pog.parameter(pog.int(alert_id))
    |> pog.returning(decode.at([0], decode.int))

  case pog.execute(query, database) {
    Ok(pog.Returned(rows: [], ..)) -> Error(NotFound)
    Ok(response) ->
      case list.length(response.rows) {
        1 -> Ok(Nil)
        _ -> Error(InvalidPersistedData)
      }
    Error(error) -> Error(error_to_persistence(error))
  }
}
