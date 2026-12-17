import gleam/dynamic/decode
import gleam/result
import pog
import pulsebeam/service.{type Service, type ServiceId}

pub type Error {
  DeniedOrMissing
  DuplicateUrl
  ActiveLimitReached
  DatabaseFailed
}

/// Only call after validation against the administrator's trusted host policy.
pub fn publish(
  database: pog.Connection,
  actor: String,
  config: Service,
) -> Result(Nil, Error) {
  use _ <- result.try(case service.has_bearer_token(config) {
    True -> Error(DeniedOrMissing)
    False -> Ok(Nil)
  })
  let url = service.url(config)
  let transaction =
    pog.transaction(database, fn(conn) {
      let lock =
        pog.query(
          "SELECT 1 FROM pg_advisory_xact_lock(hashtextextended($1, 0))",
        )
        |> pog.parameter(pog.text(url))
        |> pog.returning(decode.at([0], decode.int))
      use _ <- result.try(
        pog.execute(lock, conn) |> result.replace_error(DatabaseFailed),
      )
      let query =
        pog.query(
          "
        INSERT INTO services (id,name,url,expected_status,interval_seconds,enabled,visibility)
        SELECT $2::uuid,$3,$4,$5,$6,true,'community'
        WHERE EXISTS (SELECT 1 FROM users WHERE id=$1::uuid AND role='admin')
        AND NOT EXISTS (
          SELECT 1 FROM services WHERE visibility='community' AND url=$4
        ) RETURNING 1
        ",
        )
        |> pog.parameter(pog.text(actor))
        |> pog.parameter(
          pog.text(service.service_id_to_string(service.id(config))),
        )
        |> pog.parameter(pog.text(service.name(config)))
        |> pog.parameter(pog.text(url))
        |> pog.parameter(pog.int(service.expected_status(config)))
        |> pog.parameter(pog.int(service.interval_seconds(config)))
        |> pog.returning(decode.at([0], decode.int))
      case pog.execute(query, conn) {
        Ok(pog.Returned(rows: [1], ..)) -> Ok(Nil)
        Ok(_) -> Error(DuplicateUrl)
        Error(pog.ConstraintViolated(_, "pulsebeam_active_service_limit", _)) ->
          Error(ActiveLimitReached)
        Error(_) -> Error(DatabaseFailed)
      }
    })
  case transaction {
    Ok(Nil) -> Ok(Nil)
    Error(pog.TransactionRolledBack(error)) -> Error(error)
    Error(_) -> Error(DatabaseFailed)
  }
}

pub fn set_enabled(
  database: pog.Connection,
  actor: String,
  id: ServiceId,
  enabled: Bool,
) -> Result(Nil, Error) {
  pog.query(
    "
    UPDATE services SET enabled=$3
    WHERE id=$2::uuid AND visibility='community'
      AND EXISTS (SELECT 1 FROM users WHERE id=$1::uuid AND role='admin')
    RETURNING 1
    ",
  )
  |> pog.parameter(pog.text(actor))
  |> pog.parameter(pog.text(service.service_id_to_string(id)))
  |> pog.parameter(pog.bool(enabled))
  |> execute(database)
}

/// Remove a service from the catalogue without deleting its checks or public activity records.
pub fn archive(
  database: pog.Connection,
  actor: String,
  id: ServiceId,
) -> Result(Nil, Error) {
  pog.query(
    "
    UPDATE services SET visibility='private', enabled=false
    WHERE id=$2::uuid AND visibility='community'
      AND EXISTS (SELECT 1 FROM users WHERE id=$1::uuid AND role='admin')
    RETURNING 1
    ",
  )
  |> pog.parameter(pog.text(actor))
  |> pog.parameter(pog.text(service.service_id_to_string(id)))
  |> execute(database)
}

fn execute(
  query: pog.Query(a),
  database: pog.Connection,
) -> Result(Nil, Error) {
  case pog.execute(pog.returning(query, decode.at([0], decode.int)), database) {
    Ok(pog.Returned(rows: [1], ..)) -> Ok(Nil)
    Ok(_) -> Error(DeniedOrMissing)
    Error(pog.ConstraintViolated(_, "pulsebeam_active_service_limit", _)) ->
      Error(ActiveLimitReached)
    Error(_) -> Error(DatabaseFailed)
  }
}
