import gleam/dynamic/decode
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/string
import gleam/time/timestamp.{type Timestamp}
import pog
import pulsebeam/service.{type ServiceId}
import youid/uuid

pub type SocialError {
  NotFound
  Forbidden
  InvalidComment
  RateLimited
  QueryFailed
}

pub type Comment {
  Comment(id: String, author: String, body: String, created_at: Timestamp)
}

pub type PublicThread {
  PublicThread(comments: List(Comment), reports_last_day: Int)
}

pub type ContentKind {
  CommentContent
  FailureReportContent
}

pub type ModerationItem {
  ModerationItem(
    id: String,
    service_id: String,
    author: String,
    kind: ContentKind,
    body: Option(String),
    created_at: Timestamp,
  )
}

fn check_uuid(
  value: String,
  error: SocialError,
) -> Result(String, SocialError) {
  uuid.from_string(value)
  |> result.map(uuid.to_string)
  |> result.replace_error(error)
}

/// actor_id must come from an authenticated session, not a form field.
pub fn add_comment(
  database: pog.Connection,
  target: ServiceId,
  actor_id: String,
  body: String,
) -> Result(Nil, SocialError) {
  let body = string.trim(body)
  let invalid =
    string.byte_size(body) > 4000
    || body == ""
    || string.contains(body, "\u{0000}")
  case invalid || list.length(string.to_utf_codepoints(body)) > 1000 {
    True -> Error(InvalidComment)
    False -> {
      use actor <- result.try(check_uuid(actor_id, Forbidden))
      pog.query(
        "
        WITH allowed AS MATERIALIZED (
          SELECT s.id AS service_id, u.id AS author_id
          FROM services s CROSS JOIN users u
          WHERE s.id = $1 AND s.visibility = 'community' AND s.owner_id IS NULL
            AND u.id = $2
          FOR SHARE OF s, u
        ), written AS (
          INSERT INTO community_comments (service_id, author_id, body)
          SELECT service_id, author_id, $3 FROM allowed
          ON CONFLICT ON CONSTRAINT community_comments_rate DO NOTHING
          RETURNING id
        )
        SELECT EXISTS (SELECT 1 FROM allowed), EXISTS (SELECT 1 FROM written)
        ",
      )
      |> pog.parameter(pog.text(service.service_id_to_string(target)))
      |> pog.parameter(pog.text(actor))
      |> pog.parameter(pog.text(body))
      |> execute_write(database)
    }
  }
}

/// Reporting records community observations only and never writes service checks.
pub fn report_failure(
  database: pog.Connection,
  target: ServiceId,
  actor_id: String,
) -> Result(Nil, SocialError) {
  use actor <- result.try(check_uuid(actor_id, Forbidden))
  pog.query(
    "
    WITH allowed AS MATERIALIZED (
          SELECT s.id AS service_id, u.id AS author_id
          FROM services s CROSS JOIN users u
          WHERE s.id = $1 AND s.visibility = 'community' AND s.owner_id IS NULL
            AND u.id = $2
          FOR SHARE OF s, u
        ), written AS (
          INSERT INTO community_failure_reports (service_id, author_id)
          SELECT service_id, author_id FROM allowed
          ON CONFLICT ON CONSTRAINT community_failure_reports_rate DO NOTHING
          RETURNING id
        )
        SELECT EXISTS (SELECT 1 FROM allowed), EXISTS (SELECT 1 FROM written)
    ",
  )
  |> pog.parameter(pog.text(service.service_id_to_string(target)))
  |> pog.parameter(pog.text(actor))
  |> execute_write(database)
}

fn execute_write(
  query: pog.Query(Nil),
  database: pog.Connection,
) -> Result(Nil, SocialError) {
  let query = pog.returning(query, mutation_result())
  case pog.execute(query, database) {
    Ok(pog.Returned(rows: [#(True, True)], ..)) -> Ok(Nil)
    Ok(pog.Returned(rows: [#(True, False)], ..)) -> Error(RateLimited)
    Ok(pog.Returned(rows: [#(False, _)], ..)) -> Error(NotFound)
    Error(pog.ConstraintViolated(_, "community_comments_body", _)) ->
      Error(InvalidComment)
    _ -> Error(QueryFailed)
  }
}

fn mutation_result() -> decode.Decoder(#(Bool, Bool)) {
  use allowed <- decode.field(0, decode.bool)
  use changed <- decode.field(1, decode.bool)
  decode.success(#(allowed, changed))
}

fn public_row() -> decode.Decoder(#(Int, Option(Comment))) {
  use total <- decode.field(0, decode.int)
  use id <- decode.field(1, decode.optional(decode.string))
  use author <- decode.field(2, decode.optional(decode.string))
  use body <- decode.field(3, decode.optional(decode.string))
  use created <- decode.field(4, decode.optional(pog.timestamp_decoder()))
  let entry = case id, author, body, created {
    Some(id), Some(author), Some(body), Some(created) ->
      Some(Comment(id, author, body, created))
    _, _, _, _ -> None
  }
  decode.success(#(total, entry))
}

/// A private or missing service returns the same error and no content.
pub fn public_thread(
  database: pog.Connection,
  target: ServiceId,
) -> Result(PublicThread, SocialError) {
  let query =
    pog.query(
      "
      SELECT reports.total, comments.id::text, comments.username,
             comments.body, (extract(epoch FROM comments.created_at) * 1000000)::bigint
      FROM services AS service
      CROSS JOIN LATERAL (
        SELECT count(*) AS total FROM community_failure_reports AS report
        WHERE report.service_id = service.id AND report.moderated_at IS NULL
          AND report.created_at >= statement_timestamp() - interval '24 hours'
          AND report.created_at <= statement_timestamp()
      ) AS reports
      LEFT JOIN LATERAL (
        SELECT comment.id, u.username, comment.body, comment.created_at
        FROM community_comments AS comment JOIN users AS u ON comment.author_id = u.id
        WHERE comment.service_id = service.id AND comment.moderated_at IS NULL
        ORDER BY comment.created_at DESC, comment.id DESC LIMIT 50
      ) AS comments ON true
      WHERE service.id = $1 AND service.visibility = 'community' AND service.owner_id IS NULL
      ORDER BY comments.created_at DESC, comments.id DESC
      ",
    )
    |> pog.parameter(pog.text(service.service_id_to_string(target)))
    |> pog.returning(public_row())

  case pog.execute(query, database) {
    Ok(pog.Returned(rows: [], ..)) -> Error(NotFound)
    Ok(pog.Returned(rows: [#(count, _), ..] as rows, ..)) ->
      Ok(PublicThread(
        list.filter_map(rows, fn(row) { option.to_result(row.1, Nil) }),
        count,
      ))
    Error(_) -> Error(QueryFailed)
  }
}

fn moderation_row() -> decode.Decoder(Option(ModerationItem)) {
  use id <- decode.field(0, decode.optional(decode.string))
  use service_id <- decode.field(1, decode.optional(decode.string))
  use username <- decode.field(2, decode.optional(decode.string))
  use is_report <- decode.field(3, decode.optional(decode.bool))
  use body <- decode.field(4, decode.optional(decode.string))
  use created_at <- decode.field(5, decode.optional(pog.timestamp_decoder()))
  let item = case id, service_id, username, is_report, created_at {
    Some(id), Some(service_id), Some(username), Some(report), Some(created_at)
    ->
      Some(ModerationItem(
        id,
        service_id,
        username,
        case report {
          True -> FailureReportContent
          False -> CommentContent
        },
        body,
        created_at,
      ))
    _, _, _, _, _ -> None
  }
  decode.success(item)
}

/// Newest 100 unmoderated items, including content from withdrawn services.
pub fn moderation_queue(
  database: pog.Connection,
  actor_id: String,
) -> Result(List(ModerationItem), SocialError) {
  use actor <- result.try(check_uuid(actor_id, Forbidden))
  let query =
    pog.query(
      "
      SELECT items.id::text, items.service_id::text, author.username,
             items.is_report, items.body, (extract(epoch FROM items.created_at) * 1000000)::bigint
      FROM users AS admin
      LEFT JOIN LATERAL (
        SELECT merged.* FROM (
          (SELECT id, service_id, author_id, false AS is_report, body, created_at
           FROM community_comments WHERE moderated_at IS NULL
           ORDER BY created_at DESC, id DESC LIMIT 100)
          UNION ALL
          (SELECT id, service_id, author_id, true AS is_report, NULL AS body, created_at
           FROM community_failure_reports WHERE moderated_at IS NULL
           ORDER BY created_at DESC, id DESC LIMIT 100)
        ) AS merged ORDER BY created_at DESC, id DESC LIMIT 100
      ) AS items ON true
      LEFT JOIN users AS author ON author.id = items.author_id
      WHERE admin.id = $1 AND admin.role = 'admin'
      ORDER BY items.created_at DESC, items.id DESC
      ",
    )
    |> pog.parameter(pog.text(actor))
    |> pog.returning(moderation_row())

  case pog.execute(query, database) {
    Ok(pog.Returned(rows: [], ..)) -> Error(Forbidden)
    Ok(pog.Returned(rows:, ..)) ->
      Ok(list.filter_map(rows, fn(row) { option.to_result(row, Nil) }))
    Error(_) -> Error(QueryFailed)
  }
}

pub fn hide_comment(
  database: pog.Connection,
  actor_id: String,
  item_id: String,
) -> Result(Nil, SocialError) {
  hide(database, actor_id, item_id, CommentContent)
}

pub fn hide_report(
  database: pog.Connection,
  actor_id: String,
  item_id: String,
) -> Result(Nil, SocialError) {
  hide(database, actor_id, item_id, FailureReportContent)
}

fn hide(
  database: pog.Connection,
  actor_id: String,
  item_id: String,
  kind: ContentKind,
) -> Result(Nil, SocialError) {
  use actor <- result.try(check_uuid(actor_id, Forbidden))
  use item <- result.try(check_uuid(item_id, NotFound))
  // Only constants, not data supplied by the HTTP client, form identifiers.
  let table = case kind {
    CommentContent -> "community_comments"
    FailureReportContent -> "community_failure_reports"
  }
  let query =
    pog.query("
      WITH allowed AS MATERIALIZED (
        SELECT id FROM users WHERE id = $1 AND role = 'admin' FOR SHARE
      ), updated AS (
        UPDATE " <> table <> " AS content
        SET moderated_at = statement_timestamp(), moderator_id = allowed.id
        FROM allowed WHERE content.id = $2 AND content.moderated_at IS NULL
        RETURNING content.id
      )
      SELECT EXISTS (SELECT 1 FROM allowed), EXISTS (SELECT 1 FROM updated)
      ")
    |> pog.parameter(pog.text(actor))
    |> pog.parameter(pog.text(item))
    |> pog.returning(mutation_result())

  case pog.execute(query, database) {
    Ok(pog.Returned(rows: [#(True, True)], ..)) -> Ok(Nil)
    Ok(pog.Returned(rows: [#(True, False)], ..)) -> Error(NotFound)
    Ok(pog.Returned(rows: [#(False, _)], ..)) -> Error(Forbidden)
    _ -> Error(QueryFailed)
  }
}
