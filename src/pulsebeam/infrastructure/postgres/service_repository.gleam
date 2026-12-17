import gleam/dynamic/decode
import gleam/io
import gleam/list as gleam_list
import gleam/option.{type Option, None, Some}
import gleam/result
import pog
import pulsebeam/repository/persistence_error.{
  type PersistenceError, Conflict, ConnectionFailed, InvalidPersistedData,
  NotFound, QueryFailed,
}
import pulsebeam/service

pub fn insert(
  connection: pog.Connection,
  monitored_service: service.Service,
) -> Result(Nil, PersistenceError) {
  let query =
    pog.query(
      "
      INSERT INTO services (
        id,
        name,
        url,
        expected_status,
        interval_seconds,
        enabled,
        visibility, request_method, request_payload, request_content_type, expected_body, expected_body_mode, bearer_token_ciphertext, managed
      )
      VALUES ($1::uuid, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11, $12, $13, $14)
      ",
    )
    |> pog.parameter(
      monitored_service
      |> service.id
      |> service.service_id_to_string
      |> pog.text,
    )
    |> pog.parameter(pog.text(service.name(monitored_service)))
    |> pog.parameter(pog.text(service.url(monitored_service)))
    |> pog.parameter(pog.int(service.expected_status(monitored_service)))
    |> pog.parameter(pog.int(service.interval_seconds(monitored_service)))
    |> pog.parameter(pog.bool(service.is_enabled(monitored_service)))
    |> pog.parameter(
      pog.text(visibility_to_string(service.visibility(monitored_service))),
    )
    |> apply_request(monitored_service)

  case pog.execute(query, connection) {
    Ok(_) -> Ok(Nil)

    Error(pog.ConnectionUnavailable) -> Error(ConnectionFailed)

    Error(pog.ConstraintViolated(_, constraint, _)) ->
      case constraint == "services_pkey" {
        True -> Error(Conflict)
        False -> Error(QueryFailed)
      }

    Error(_) -> Error(QueryFailed)
  }
}

fn visibility_to_string(visibility: service.Visibility) -> String {
  case visibility {
    service.Community -> "community"
    service.Private -> "private"
  }
}

fn service_row_decoder() -> decode.Decoder(ServiceRow) {
  use id <- decode.field(0, decode.string)
  use name <- decode.field(1, decode.string)
  use url <- decode.field(2, decode.string)
  use expected_status <- decode.field(3, decode.int)
  use interval_seconds <- decode.field(4, decode.int)
  use enabled <- decode.field(5, decode.bool)
  use visibility <- decode.field(6, decode.string)

  use method <- decode.field(7, decode.string)
  use payload <- decode.field(8, decode.string)
  use content_type <- decode.field(9, decode.string)
  use expected_body <- decode.field(10, decode.string)
  use expected_body_mode <- decode.field(11, decode.string)
  use bearer_token_ciphertext <- decode.field(
    12,
    decode.optional(decode.string),
  )
  use managed <- decode.field(13, decode.bool)
  decode.success(ServiceRow(
    id:,
    name:,
    url:,
    expected_status:,
    interval_seconds:,
    enabled:,
    visibility:,
    request_config: service.RequestConfig(
      method,
      payload,
      content_type,
      expected_body,
      expected_body_mode,
    ),
    bearer_token_ciphertext:,
    managed:,
  ))
}

type ServiceRow {
  ServiceRow(
    id: String,
    name: String,
    url: String,
    expected_status: Int,
    interval_seconds: Int,
    enabled: Bool,
    visibility: String,
    request_config: service.RequestConfig,
    bearer_token_ciphertext: Option(String),
    managed: Bool,
  )
}

fn visibility_from_string(
  value: String,
) -> Result(service.Visibility, PersistenceError) {
  case value {
    "community" -> Ok(service.Community)

    "private" -> Ok(service.Private)

    _ -> Error(InvalidPersistedData)
  }
}

fn row_to_service(
  row: ServiceRow,
) -> Result(service.Service, PersistenceError) {
  let ServiceRow(
    id,
    name,
    url,
    expected_status,
    interval_seconds,
    enabled,
    visibility,
    request_config,
    bearer_token_ciphertext,
    managed,
  ) = row

  use service_id <- result.try(
    service.service_id_from_string(id)
    |> result.map_error(fn(_) { InvalidPersistedData }),
  )

  use service_visibility <- result.try(visibility_from_string(visibility))

  service.reconstitute(
    service_id,
    name,
    url,
    expected_status,
    interval_seconds,
    enabled,
    service_visibility,
  )
  |> result.try(fn(config) { service.with_request(config, request_config) })
  |> result.map(fn(config) {
    service.with_bearer_token_ciphertext(config, bearer_token_ciphertext)
    |> service.with_managed(managed)
  })
  |> result.map_error(fn(_) { InvalidPersistedData })
}

pub fn find_by_id(
  connection: pog.Connection,
  id: service.ServiceId,
) -> Result(Option(service.Service), PersistenceError) {
  let query =
    pog.query(
      "
      SELECT
        id::text,
        name,
        url,
        expected_status,
        interval_seconds,
        enabled,
        visibility, request_method, request_payload, request_content_type, expected_body, expected_body_mode, bearer_token_ciphertext, managed
      FROM services
      WHERE id = $1::uuid
      LIMIT 1
      ",
    )
    |> pog.parameter(
      id
      |> service.service_id_to_string
      |> pog.text,
    )
    |> pog.returning(service_row_decoder())

  case pog.execute(query, connection) {
    Ok(pog.Returned(rows: [], ..)) -> Ok(None)

    Ok(pog.Returned(rows: [row, ..], ..)) ->
      case row_to_service(row) {
        Ok(monitored_service) -> Ok(Some(monitored_service))

        Error(error) -> Error(error)
      }

    Error(pog.ConnectionUnavailable) -> Error(ConnectionFailed)

    Error(pog.UnexpectedResultType(_)) -> Error(InvalidPersistedData)

    Error(_) -> Error(QueryFailed)
  }
}

pub fn update(
  connection: pog.Connection,
  monitored_service: service.Service,
) -> Result(Nil, PersistenceError) {
  let query =
    pog.query(
      "
      UPDATE services
      SET
        name = $2,
        url = $3,
        expected_status = $4,
        interval_seconds = $5,
        enabled = $6,
        visibility = $7, request_method = $8, request_payload = $9, request_content_type = $10, expected_body = $11, expected_body_mode = $12, bearer_token_ciphertext = $13, managed = $14
      WHERE id = $1::uuid
      ",
    )
    |> pog.parameter(
      monitored_service
      |> service.id
      |> service.service_id_to_string
      |> pog.text,
    )
    |> pog.parameter(pog.text(service.name(monitored_service)))
    |> pog.parameter(pog.text(service.url(monitored_service)))
    |> pog.parameter(pog.int(service.expected_status(monitored_service)))
    |> pog.parameter(pog.int(service.interval_seconds(monitored_service)))
    |> pog.parameter(pog.bool(service.is_enabled(monitored_service)))
    |> pog.parameter(
      pog.text(visibility_to_string(service.visibility(monitored_service))),
    )
    |> apply_request(monitored_service)

  case pog.execute(query, connection) {
    Ok(pog.Returned(count: 0, ..)) -> Error(NotFound)

    Ok(_) -> Ok(Nil)

    Error(pog.ConnectionUnavailable) -> Error(ConnectionFailed)

    Error(_) -> Error(QueryFailed)
  }
}

pub type MonitoringSnapshot {
  MonitoringSnapshot(services: List(service.Service), invalid_rows: Int)
}

pub fn list(
  connection: pog.Connection,
) -> Result(List(service.Service), PersistenceError) {
  use rows <- result.try(list_rows(connection, False))
  gleam_list.try_map(rows, row_to_service)
}

/// The monitor can keep valid services running even if a legacy row is bad.
/// A database/decoder failure is not an empty snapshot.
pub fn monitoring_snapshot(
  connection: pog.Connection,
) -> Result(MonitoringSnapshot, PersistenceError) {
  use rows <- result.try(list_rows(connection, True))
  let snapshot =
    gleam_list.fold(
      gleam_list.take(rows, 64),
      MonitoringSnapshot([], 0),
      fn(snapshot, row) {
        case row_to_service(row) {
          Ok(config) ->
            MonitoringSnapshot(
              [config, ..snapshot.services],
              snapshot.invalid_rows,
            )
          Error(_) ->
            MonitoringSnapshot(snapshot.services, snapshot.invalid_rows + 1)
        }
      },
    )
  case gleam_list.length(rows) > 64 {
    True ->
      io.println_error(
        "Active service limit exceeded; excess monitors deferred",
      )
    False -> Nil
  }
  Ok(MonitoringSnapshot(
    gleam_list.reverse(snapshot.services),
    snapshot.invalid_rows,
  ))
}

fn list_rows(
  connection: pog.Connection,
  monitoring_only: Bool,
) -> Result(List(ServiceRow), PersistenceError) {
  let query =
    pog.query("
        SELECT
          id::text,
          name,
          url,
          expected_status,
          interval_seconds,
          enabled,
          visibility, request_method, request_payload, request_content_type, expected_body, expected_body_mode, bearer_token_ciphertext, managed
        FROM services
      " <> case monitoring_only {
      True -> " WHERE enabled ORDER BY id LIMIT 65"
      False -> " ORDER BY name ASC, id ASC"
    })
    |> pog.returning(service_row_decoder())

  case pog.execute(query, connection) {
    Ok(pog.Returned(rows: rows, ..)) -> Ok(rows)

    Error(pog.ConnectionUnavailable) -> Error(ConnectionFailed)

    Error(pog.UnexpectedResultType(_)) -> Error(InvalidPersistedData)

    Error(_) -> Error(QueryFailed)
  }
}

fn apply_request(query: pog.Query(a), config: service.Service) -> pog.Query(a) {
  let req = service.request_config(config)
  query
  |> pog.parameter(pog.text(req.method))
  |> pog.parameter(pog.text(req.payload))
  |> pog.parameter(pog.text(req.content_type))
  |> pog.parameter(pog.text(req.expected_body))
  |> pog.parameter(pog.text(req.expected_body_mode))
  |> pog.parameter(pog.nullable(
    pog.text,
    service.bearer_token_ciphertext(config),
  ))
  |> pog.parameter(pog.bool(service.is_managed(config)))
}
