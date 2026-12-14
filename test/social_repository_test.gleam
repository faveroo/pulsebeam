import gleam/dynamic/decode
import gleam/list
import gleam/option.{None, Some}
import gleam/string
import pog
import pulsebeam/infrastructure/postgres/community_content_repository as social
import pulsebeam/infrastructure/postgres/service_repository
import pulsebeam/service
import support/postgres
import youid/uuid

fn with_transaction(run: fn(pog.Connection) -> Nil) -> Nil {
  let assert Error(pog.TransactionRolledBack(Nil)) =
    pog.transaction(postgres.database(), fn(connection) {
      run(connection)
      Error(Nil)
    })
  Nil
}

fn user(connection: pog.Connection, role: String) -> String {
  let id = uuid.v7() |> uuid.to_string
  let assert Ok(_) =
    pog.query(
      "INSERT INTO users (id, username, password_hash, role)
       VALUES ($1::uuid, $2, crypt('not-a-production-password', gen_salt('bf', 4)), $3)",
    )
    |> pog.parameter(pog.text(id))
    |> pog.parameter(pog.text("tester" <> string.slice(id, 24, 12)))
    |> pog.parameter(pog.text(role))
    |> pog.execute(connection)
  id
}

fn monitored(
  connection: pog.Connection,
  visibility: service.Visibility,
) -> service.ServiceId {
  let assert Ok(config) =
    service.new(
      "Synthetic target",
      "https://fixture.invalid/health",
      200,
      60,
      visibility,
    )
  let assert Ok(Nil) = service_repository.insert(connection, config)
  service.id(config)
}

fn scalar(connection: pog.Connection, sql: String, parameter: String) -> Int {
  let assert Ok(pog.Returned(rows: [count], ..)) =
    pog.query(sql)
    |> pog.parameter(pog.text(parameter))
    |> pog.returning(decode.at([0], decode.int))
    |> pog.execute(connection)
  count
}

pub fn community_access_and_rate_constraints_test() {
  with_transaction(fn(connection) {
    let public = monitored(connection, service.Community)
    let private = monitored(connection, service.Private)
    let member = user(connection, "member")
    let outsider = uuid.v7() |> uuid.to_string

    assert social.public_thread(connection, private) == Error(social.NotFound)
    assert social.add_comment(connection, private, member, "No")
      == Error(social.NotFound)
    assert social.report_failure(connection, private, member)
      == Error(social.NotFound)
    assert social.add_comment(connection, public, outsider, "No")
      == Error(social.NotFound)
    assert social.report_failure(connection, public, outsider)
      == Error(social.NotFound)
    assert social.add_comment(connection, public, member, " \t ")
      == Error(social.InvalidComment)

    let assert Ok(Nil) =
      social.add_comment(connection, public, member, "  Observed a timeout.  ")
    let assert Error(social.RateLimited) =
      social.add_comment(connection, public, member, "Again")
    let assert Ok(Nil) = social.report_failure(connection, public, member)
    let assert Error(social.RateLimited) =
      social.report_failure(connection, public, member)

    let assert Ok(social.PublicThread([comment], 1)) =
      social.public_thread(connection, public)
    assert comment.body == "Observed a timeout."
    assert scalar(
        connection,
        "SELECT count(*) FROM service_checks WHERE service_id = $1::uuid",
        service.service_id_to_string(public),
      )
      == 0
  })
}

pub fn moderator_role_and_audit_preserve_original_content_test() {
  with_transaction(fn(connection) {
    let public = monitored(connection, service.Community)
    let member = user(connection, "member")
    let admin = user(connection, "admin")
    let assert Ok(Nil) =
      social.add_comment(
        connection,
        public,
        member,
        "<script>Display as text</script>",
      )
    let assert Ok(Nil) = social.report_failure(connection, public, member)

    let assert Ok(all_items) = social.moderation_queue(connection, admin)
    let items =
      list.filter(all_items, fn(item) {
        item.service_id == service.service_id_to_string(public)
      })
    let assert Ok(comment) =
      list.find(items, fn(item) { item.kind == social.CommentContent })
    let assert Ok(report) =
      list.find(items, fn(item) { item.kind == social.FailureReportContent })
    assert comment.body == Some("<script>Display as text</script>")
    assert report.body == None
    assert report.service_id == service.service_id_to_string(public)
    assert social.moderation_queue(connection, member)
      == Error(social.Forbidden)
    assert social.hide_comment(connection, member, comment.id)
      == Error(social.Forbidden)
    assert social.hide_report(connection, member, report.id)
      == Error(social.Forbidden)
    assert social.hide_comment(connection, admin, comment.id) == Ok(Nil)
    assert social.hide_report(connection, admin, report.id) == Ok(Nil)
    assert social.public_thread(connection, public)
      == Ok(social.PublicThread([], 0))
    let assert Ok(remaining) = social.moderation_queue(connection, admin)
    assert !list.any(remaining, fn(item) {
      item.service_id == service.service_id_to_string(public)
    })
    assert scalar(
        connection,
        "SELECT count(*) FROM community_comments
       WHERE id = $1::uuid AND moderator_id IS NOT NULL AND moderated_at >= created_at",
        comment.id,
      )
      == 1
    assert scalar(
        connection,
        "SELECT count(*) FROM community_failure_reports
       WHERE id = $1::uuid AND moderator_id IS NOT NULL AND moderated_at >= created_at",
        report.id,
      )
      == 1
  })
}

pub fn historical_reports_do_not_inflate_past_24_hours_test() {
  with_transaction(fn(connection) {
    let public = monitored(connection, service.Community)
    let member = user(connection, "member")
    let assert Ok(_) =
      pog.query(
        "INSERT INTO community_failure_reports (service_id, author_id, created_at)
         VALUES ($1::uuid, $2::uuid, statement_timestamp() - interval '25 hours')",
      )
      |> pog.parameter(pog.text(service.service_id_to_string(public)))
      |> pog.parameter(pog.text(member))
      |> pog.execute(connection)
    assert social.public_thread(connection, public)
      == Ok(social.PublicThread([], 0))
    let assert Ok(Nil) = social.report_failure(connection, public, member)
    assert social.public_thread(connection, public)
      == Ok(social.PublicThread([], 1))
  })
}

pub fn private_after_withdrawal_hides_existing_community_content_test() {
  with_transaction(fn(connection) {
    let public = monitored(connection, service.Community)
    let member = user(connection, "member")
    let assert Ok(Nil) =
      social.add_comment(
        connection,
        public,
        member,
        "Not public after withdrawal",
      )
    let assert Ok(Nil) = social.report_failure(connection, public, member)

    // This is the admin-catalog withdrawal model: preserve history, remove public visibility.
    let assert Ok(_) =
      pog.query(
        "UPDATE services SET visibility = 'private', enabled = false WHERE id = $1::uuid",
      )
      |> pog.parameter(pog.text(service.service_id_to_string(public)))
      |> pog.execute(connection)

    assert social.public_thread(connection, public) == Error(social.NotFound)
    assert social.report_failure(connection, public, member)
      == Error(social.NotFound)
    let admin = user(connection, "admin")
    let assert Ok(items) = social.moderation_queue(connection, admin)
    assert list.count(items, fn(item) {
        item.service_id == service.service_id_to_string(public)
      })
      == 2
    Nil
  })
}
