import gleam/dynamic/decode
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/string
import pog

pub type Role {
  Member
  Admin
}

pub type User {
  User(id: String, username: String, role: Role)
}

pub opaque type Session {
  Session(user: User, token: String, csrf_token: String)
}

pub type Error {
  InvalidInput
  InvalidCredentials
  UsernameTaken
  InvalidInvite
  DatabaseFailure
}

pub fn session_user(session: Session) -> User {
  session.user
}

pub fn session_token(session: Session) -> String {
  session.token
}

pub fn session_csrf(session: Session) -> String {
  session.csrf_token
}

fn client_username(input: String) -> Result(String, Nil) {
  let value = string.lowercase(string.trim(input))
  case
    string.byte_size(value) >= 3
    && string.byte_size(value) <= 32
    && list.all(string.to_graphemes(value), fn(c) {
      string.contains("abcdefghijklmnopqrstuvwxyz0123456789_", c)
    })
  {
    True -> Ok(value)
    False -> Error(Nil)
  }
}

fn new_password(password: String) -> Bool {
  let size = string.byte_size(password)
  size >= 12 && size <= 72 && !string.contains(password, "\u{0000}")
}

fn valid_token(token: String) -> Bool {
  string.byte_size(token) == 64
  && list.all(string.to_graphemes(token), fn(c) {
    string.contains("0123456789abcdef", c)
  })
}

fn user_decoder() -> decode.Decoder(User) {
  use id <- decode.field(0, decode.string)
  use username <- decode.field(1, decode.string)
  use role <- decode.field(2, decode.string)
  case role {
    "member" -> decode.success(User(id, username, Member))
    "admin" -> decode.success(User(id, username, Admin))
    _ -> decode.failure(User(id, username, Member), "role")
  }
}

fn session_decoder() -> decode.Decoder(Session) {
  use user <- decode.then(user_decoder())
  use token <- decode.field(3, decode.string)
  use csrf_token <- decode.field(4, decode.string)
  decode.success(Session(user, token, csrf_token))
}

/// Registration never grants administrative privileges.
pub fn register(
  db: pog.Connection,
  username: String,
  password: String,
) -> Result(User, Error) {
  case client_username(username), new_password(password) {
    Ok(username), True ->
      case
        pog.query(
          "
        INSERT INTO users (username, password_hash)
        VALUES ($1, crypt($2, gen_salt('bf', 12)))
        ON CONFLICT (username) DO NOTHING
        RETURNING id::text, username, role
      ",
        )
        |> pog.parameter(pog.text(username))
        |> pog.parameter(pog.text(password))
        |> pog.returning(user_decoder())
        |> pog.execute(db)
      {
        Ok(pog.Returned(rows: [user], ..)) -> Ok(user)
        Ok(pog.Returned(rows: [], ..)) -> Error(UsernameTaken)
        _ -> Error(DatabaseFailure)
      }
    _, _ -> Error(InvalidInput)
  }
}

/// A username-bound code is redeemed only when the member account is created.
pub fn register_invited(
  db: pog.Connection,
  username: String,
  password: String,
  invite: String,
) -> Result(User, Error) {
  let invite = string.trim(invite)
  case client_username(username), new_password(password), valid_token(invite) {
    Ok(username), True, True ->
      case
        pog.query(
          "
        WITH allowed AS MATERIALIZED (
          SELECT username FROM registration_invites
          WHERE username = $1 AND token_hash = digest($3::text, 'sha256')
            AND used_at IS NULL AND expires_at > clock_timestamp()
          FOR UPDATE
        ), created AS (
          INSERT INTO users (username, password_hash)
          SELECT username, crypt($2, gen_salt('bf', 12)) FROM allowed
          ON CONFLICT (username) DO NOTHING
          RETURNING id::text, username, role
        ), redeemed AS (
          UPDATE registration_invites i SET used_at = clock_timestamp()
          FROM created c WHERE i.username = c.username RETURNING i.username
        )
        SELECT c.id, c.username, c.role FROM created c JOIN redeemed r USING (username)
      ",
        )
        |> pog.parameter(pog.text(username))
        |> pog.parameter(pog.text(password))
        |> pog.parameter(pog.text(invite))
        |> pog.returning(user_decoder())
        |> pog.execute(db)
      {
        Ok(pog.Returned(rows: [user], ..)) -> Ok(user)
        Ok(pog.Returned(rows: [], ..)) -> Error(InvalidInvite)
        _ -> Error(DatabaseFailure)
      }
    Ok(_), True, False -> Error(InvalidInvite)
    _, _, _ -> Error(InvalidInput)
  }
}

/// Uses a random 256-bit bearer credential; PostgreSQL only stores its digest.
/// Rate-limit authentication requests at the trusted HTTP ingress.
pub fn login(
  db: pog.Connection,
  username: String,
  password: String,
) -> Result(Session, Error) {
  case client_username(username), new_password(password) {
    Ok(username), True ->
      case
        pog.query(
          "
        WITH selected AS MATERIALIZED (
          SELECT id, username, role, password_hash FROM users WHERE username = $1
        ), verified AS MATERIALIZED (
          SELECT crypt(
            $2,
            COALESCE(
              (SELECT password_hash FROM selected),
              '$2a$12$4QFXUf7gTJv9i6miDU8vN.6j1uF3kJ9zWlH/wFGL94bO1RYiYInoW'
            )
          ) AS candidate_hash
        ), credential AS MATERIALIZED (
          SELECT encode(gen_random_bytes(32), 'hex') AS secret
        ), issued AS (
          INSERT INTO user_sessions (token_hash, user_id, expires_at)
          SELECT digest(secret, 'sha256'), id, now() + interval '12 hours'
          FROM selected, verified, credential
          WHERE selected.password_hash = verified.candidate_hash
          RETURNING user_id
        )
        SELECT selected.id::text, selected.username, selected.role, secret,
               encode(hmac('pulsebeam:csrf:v1', secret, 'sha256'), 'hex')
        FROM issued JOIN selected ON issued.user_id = selected.id
        CROSS JOIN credential
      ",
        )
        |> pog.parameter(pog.text(username))
        |> pog.parameter(pog.text(password))
        |> pog.returning(session_decoder())
        |> pog.execute(db)
      {
        Ok(pog.Returned(rows: [session], ..)) -> Ok(session)
        Ok(pog.Returned(rows: [], ..)) -> Error(InvalidCredentials)
        _ -> Error(DatabaseFailure)
      }
    _, _ -> Error(InvalidCredentials)
  }
}

/// Looks up a session by the current cookie and reads the user's current role.
pub fn find_session(
  db: pog.Connection,
  token: String,
) -> Result(Option(Session), Error) {
  case valid_token(token) {
    False -> Ok(None)
    True ->
      case
        pog.query(
          "
        SELECT u.id::text, u.username, u.role, $1::text,
               encode(hmac('pulsebeam:csrf:v1', $1::text, 'sha256'), 'hex')
        FROM user_sessions s JOIN users u ON u.id = s.user_id
        WHERE s.token_hash = digest($1::text, 'sha256') AND s.expires_at > now()
      ",
        )
        |> pog.parameter(pog.text(token))
        |> pog.returning(session_decoder())
        |> pog.execute(db)
      {
        Ok(pog.Returned(rows: [session], ..)) -> Ok(Some(session))
        Ok(pog.Returned(rows: [], ..)) -> Ok(None)
        _ -> Error(DatabaseFailure)
      }
  }
}

@external(erlang, "crypto", "hash_equals")
fn hash_equals(left: BitArray, right: BitArray) -> Bool

pub fn verify_csrf(session: Session, token: String) -> Bool {
  valid_token(token) && hash_equals(<<session.csrf_token:utf8>>, <<token:utf8>>)
}

/// Success also covers already revoked or unknown tokens.
pub fn revoke(db: pog.Connection, token: String) -> Result(Nil, Error) {
  case valid_token(token) {
    False -> Ok(Nil)
    True ->
      case
        pog.query(
          "DELETE FROM user_sessions WHERE token_hash = digest($1::text, 'sha256')",
        )
        |> pog.parameter(pog.text(token))
        |> pog.execute(db)
      {
        Ok(_) -> Ok(Nil)
        _ -> Error(DatabaseFailure)
      }
  }
}

pub fn prune_expired(db: pog.Connection) -> Result(Int, Error) {
  case
    pog.execute(
      pog.query("DELETE FROM user_sessions WHERE expires_at <= now()"),
      db,
    )
  {
    Ok(pog.Returned(count:, ..)) -> Ok(count)
    _ -> Error(DatabaseFailure)
  }
}
