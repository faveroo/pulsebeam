import gleam/bit_array
import gleam/http.{Get, Post}
import gleam/http/request.{type Request}
import gleam/http/response.{type Response}
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/string
import gleam/time/timestamp
import gleam/uri
import mist
import pog
import pulsebeam/bearer_token
import pulsebeam/infrastructure/postgres/accounts.{type Session}
import pulsebeam/infrastructure/postgres/incidents_repository as incidents
import pulsebeam/infrastructure/postgres/private_services.{
  type Settings, Settings,
}
import pulsebeam/json_fields
import pulsebeam/private_endpoint
import pulsebeam/service.{type Service}
import pulsebeam/web/icons
import pulsebeam/web/private_monitor
import pulsebeam/web/render

pub type Config {
  Config(
    origin: String,
    secure: Bool,
    status_enabled: Bool,
    social_enabled: Bool,
    registration_open: Bool,
    invite_only: Bool,
    allowed_hosts: List(String),
    post_hosts: List(String),
  )
}

pub type WebRequest =
  Request(mist.Connection)

pub type WebResponse =
  Response(mist.ResponseData)

pub type Form =
  List(#(String, String))

const cookie_name = "pulsebeam_session"

pub fn authorization(
  req: WebRequest,
  database: pog.Connection,
) -> Result(Session, WebResponse) {
  case list.key_find(request.get_cookies(req), cookie_name) {
    Error(_) -> Error(redirect("/login"))
    Ok(token) ->
      case accounts.find_session(database, token) {
        Ok(Some(session)) -> Ok(session)
        Ok(None) -> Error(redirect("/login"))
        Error(_) ->
          Error(render.html(503, "Indisponível", "<p>Tente novamente.</p>"))
      }
  }
}

fn set_cookie(
  res: WebResponse,
  config: Config,
  token: String,
  age: Int,
) -> WebResponse {
  let secure = case config.secure {
    True -> "; Secure"
    False -> ""
  }
  response.set_header(
    res,
    "set-cookie",
    cookie_name
      <> "="
      <> token
      <> "; Path=/; HttpOnly; SameSite=Lax; Max-Age="
      <> int.to_string(age)
      <> secure,
  )
}

pub fn redirect(location: String) -> WebResponse {
  render.send(303, "text/plain; charset=utf-8", "")
  |> response.set_header("location", location)
}

pub fn error_response(status: Int, message: String) -> WebResponse {
  render.html(status, "PulseBeam", "<p>" <> render.escape(message) <> "</p>")
}

pub fn field(form: Form, name: String) -> String {
  list.key_find(form, name) |> result.unwrap("")
}

pub fn read_form(req: WebRequest, config: Config) -> Result(Form, WebResponse) {
  let headers_ok =
    request.get_header(req, "origin") == Ok(config.origin)
    && request.get_header(req, "content-type")
    == Ok("application/x-www-form-urlencoded")
    && request.get_header(req, "transfer-encoding") == Error(Nil)
  let size = request.get_header(req, "content-length") |> result.try(int.parse)
  case headers_ok, size {
    False, _ ->
      Error(error_response(
        403,
        "Origem ou formato do formulário não permitido.",
      ))
    True, Ok(bytes) if bytes > 0 && bytes <= 65_536 ->
      case mist.read_body(req, max_body_limit: 65_536) {
        Ok(body) ->
          case bit_array.to_string(body.body) |> result.try(uri.parse_query) {
            Ok(form) ->
              case list.length(form) <= 20 {
                True -> Ok(form)
                False -> Error(error_response(400, "Formulário inválido."))
              }
            _ -> Error(error_response(400, "Formulário inválido."))
          }
        Error(_) -> Error(error_response(400, "Formulário inválido."))
      }
    _, _ -> Error(error_response(400, "Tamanho de formulário inválido."))
  }
}

/// All authenticated writes require both exact Origin and a session nonce.
pub fn protected_form(
  req: WebRequest,
  config: Config,
  session: Session,
) -> Result(Form, WebResponse) {
  use form <- result.try(read_form(req, config))
  case accounts.verify_csrf(session, field(form, "csrf")) {
    True -> Ok(form)
    False -> Error(error_response(403, "Formulário expirado ou inválido."))
  }
}

pub fn form_start(path: String, session: Session) -> String {
  "<form action='"
  <> render.escape(path)
  <> "' method='post'><input type='hidden' name='csrf' value='"
  <> render.escape(accounts.session_csrf(session))
  <> "'>"
}

pub fn button_form(path: String, session: Session, text: String) -> String {
  form_start(path, session)
  <> "<button>"
  <> render.escape(text)
  <> "</button></form>"
}

pub fn input(name: String, label: String, value: String) -> String {
  "<label class='field'>"
  <> render.escape(label)
  <> " <input required name='"
  <> render.escape(name)
  <> "' value='"
  <> render.escape(value)
  <> "'></label>"
}

pub fn settings(form: Form) -> Result(Settings, Nil) {
  use status <- result.try(int.parse(field(form, "status")))
  use interval <- result.try(int.parse(field(form, "interval")))
  let method = case field(form, "request_method") {
    "" -> "GET"
    value -> value
  }
  let custom =
    service.RequestConfig(
      method,
      field(form, "request_payload"),
      field(form, "request_content_type"),
      field(form, "expected_body"),
      case field(form, "expected_body_mode") {
        "" -> "contains"
        value -> value
      },
    )
  use _ <- result.try(
    case
      service.valid_request(custom)
      && { method != "POST" || field(form, "confirm_post") == "on" }
    {
      True -> Ok(Nil)
      False -> Error(Nil)
    },
  )
  let token = field(form, "bearer_token")
  use token_action <- result.try(
    case token == "", field(form, "remove_bearer_token") == "on" {
      True, True -> Ok(bearer_token.RemoveToken)
      True, False -> Ok(bearer_token.KeepToken)
      False, True -> Error(Nil)
      False, False ->
        case bearer_token.valid_token(token) {
          True -> Ok(bearer_token.ReplaceToken(token))
          False -> Error(Nil)
        }
    },
  )
  Ok(Settings(
    field(form, "name"),
    field(form, "url"),
    status,
    interval,
    field(form, "enabled") == "on",
    custom,
    token_action,
  ))
}

pub fn settings_inputs(
  name: String,
  url: String,
  status: Int,
  interval: Int,
  enabled: Bool,
) -> String {
  settings_fields(
    name,
    url,
    int.to_string(status),
    int.to_string(interval),
    enabled,
  )
}

fn settings_fields(
  name: String,
  url: String,
  status: String,
  interval: String,
  enabled: Bool,
) -> String {
  let checked = case enabled {
    True -> " checked"
    False -> ""
  }
  input("name", "Nome", name)
  <> input("url", "URL HTTPS", url)
  <> input("status", "HTTP esperado", status)
  <> input("interval", "Intervalo (s)", interval)
  <> "<label><input type='checkbox' name='enabled'"
  <> checked
  <> "> Monitorar</label><br>"
}

// Render only an explicit safe projection of an authenticated submission.
// Credentials and confirmation fields are deliberately absent from this type.
type MonitorDraft {
  MonitorDraft(
    name: String,
    url: String,
    status: String,
    interval: String,
    enabled: Bool,
    custom: service.RequestConfig,
  )
}

type MonitorError {
  MonitorError(status: Int, message: String, draft: MonitorDraft)
}

fn blank_draft() -> MonitorDraft {
  MonitorDraft("", "", "200", "60", True, service.default_request())
}

fn saved_draft(config: Service) -> MonitorDraft {
  MonitorDraft(
    service.name(config),
    service.url(config),
    int.to_string(service.expected_status(config)),
    int.to_string(service.interval_seconds(config)),
    service.is_enabled(config),
    service.request_config(config),
  )
}

// Never redisplay credential fields, even if an exact submitted secret was
// accidentally pasted into another field. Drop oversized or NUL-containing
// strings instead of truncating request bodies into different requests.
fn safe_draft_field(form: Form, name: String, max_bytes: Int) -> String {
  let value = field(form, name)
  let credentials =
    list.filter(
      [
        field(form, "bearer_token"),
        field(form, "password"),
        field(form, "csrf"),
      ],
      fn(secret) { secret != "" },
    )
  case
    string.byte_size(value) <= max_bytes
    && !string.contains(value, "\u{0000}")
    && !list.any(credentials, fn(secret) { string.contains(value, secret) })
  {
    True -> value
    False -> ""
  }
}

fn submitted_draft(form: Form, config: Config) -> MonitorDraft {
  let url = safe_draft_field(form, "url", 2048)
  let url = case
    private_endpoint.allowed(string.trim(url), config.allowed_hosts)
  {
    True -> url
    False -> ""
  }
  let method = case field(form, "request_method") {
    "POST" -> "POST"
    "HEAD" -> "HEAD"
    _ -> "GET"
  }
  let mode = case field(form, "expected_body_mode") {
    "json_fields" -> "json_fields"
    _ -> "contains"
  }
  let submitted_type = field(form, "request_content_type")
  let content_type = case submitted_type {
    "application/json"
    | "text/plain"
    | "application/xml"
    | "application/x-www-form-urlencoded" -> submitted_type
    _ -> ""
  }
  MonitorDraft(
    safe_draft_field(form, "name", 512),
    url,
    safe_draft_field(form, "status", 32),
    safe_draft_field(form, "interval", 32),
    field(form, "enabled") == "on",
    service.RequestConfig(
      method,
      safe_draft_field(form, "request_payload", 8192),
      content_type,
      safe_draft_field(form, "expected_body", 1024),
      mode,
    ),
  )
}

fn invalid_monitor(
  form: Form,
  config: Config,
  status: Int,
  message: String,
) -> MonitorError {
  MonitorError(status, message, submitted_draft(form, config))
}

fn draft_inputs(draft: MonitorDraft) -> String {
  settings_fields(
    draft.name,
    draft.url,
    draft.status,
    draft.interval,
    draft.enabled,
  )
  <> "<p class='muted'>Limites: 25 serviços privados por conta e 64 serviços ativos por instalação.</p>"
  <> request_inputs(draft.custom)
}

fn retry_help() -> String {
  "<p class='validation-help'>Revise os campos. Valores inseguros ou acima dos limites não são reapresentados; uma URL não autorizada é removida. Se necessário, informe novamente o token. Confirme novamente POST ou a remoção de credencial antes de salvar.</p>"
}

fn new_monitor(
  session: Session,
  status_enabled: Bool,
  failure: Option(MonitorError),
) -> WebResponse {
  let #(status, draft, feedback) = case failure {
    None -> #(200, blank_draft(), "")
    Some(error) -> #(
      error.status,
      error.draft,
      "<div tabindex='-1' autofocus data-monitor-error>"
        <> form_error(error.message, "service-create-error")
        <> retry_help()
        <> "</div>",
    )
  }
  render.html_for(
    status_enabled,
    status,
    "Novo serviço privado",
    "<a class='backlink' href='/my'>"
      <> icons.svg(icons.ArrowLeft)
      <> "My PulseBeam</a><section class='card form-panel'><h1>Novo serviço privado</h1><p class='muted'>Somente você poderá ver o histórico.</p>"
      <> feedback
      <> form_start("/my/new", session)
      <> draft_inputs(draft)
      <> token_inputs(False)
      <> "<button type='submit'>Criar</button></form></section>",
  )
}

pub fn handle(
  req: WebRequest,
  db: pog.Connection,
  config: Config,
) -> Option(WebResponse) {
  let path = request.path_segments(req)
  case req.method, path {
    Get, [] if !config.status_enabled ->
      Some(case authorization(req, db) {
        Ok(_) -> redirect("/my")
        Error(res) -> res
      })
    Get, ["login"] -> Some(credentials_page(config, Login, 200, "", None))
    Get, ["register"] if config.registration_open || config.invite_only ->
      Some(credentials_page(config, Register, 200, "", None))
    Post, ["login"] ->
      Some(case read_form(req, config) {
        Ok(form) -> {
          let username = field(form, "username")
          case accounts.login(db, username, field(form, "password")) {
            Ok(session) ->
              set_cookie(
                redirect("/my"),
                config,
                accounts.session_token(session),
                43_200,
              )
            Error(accounts.DatabaseFailure) ->
              credentials_page(
                config,
                Login,
                503,
                username,
                Some("Login indisponível no momento. Tente novamente."),
              )
            Error(_) ->
              credentials_page(
                config,
                Login,
                401,
                username,
                Some("Usuário ou senha inválidos."),
              )
          }
        }
        Error(res) -> credentials_request_error(config, Login, res)
      })
    Post, ["register"] if config.registration_open || config.invite_only ->
      Some(case read_form(req, config) {
        Ok(form) -> {
          let username = field(form, "username")
          let password = field(form, "password")
          let registration = case config.invite_only {
            True ->
              accounts.register_invited(
                db,
                username,
                password,
                field(form, "invite"),
              )
            False -> accounts.register(db, username, password)
          }
          case registration {
            Ok(_) -> redirect("/login")
            Error(accounts.InvalidInvite) ->
              credentials_page(
                config,
                Register,
                400,
                username,
                Some(
                  "Convite inválido ou expirado para este usuário. Confira o código ou peça outro.",
                ),
              )
            Error(accounts.InvalidInput) ->
              credentials_page(
                config,
                Register,
                400,
                username,
                Some(
                  "Use 3 a 32 letras, números ou _ no usuário e uma senha de 12 a 72 bytes.",
                ),
              )
            Error(accounts.DatabaseFailure) ->
              credentials_page(
                config,
                Register,
                503,
                username,
                Some("Cadastro indisponível no momento. Tente novamente."),
              )
            Error(_) ->
              credentials_page(
                config,
                Register,
                400,
                username,
                Some(
                  "Não foi possível criar a conta. Tente outro nome de usuário.",
                ),
              )
          }
        }
        Error(res) -> credentials_request_error(config, Register, res)
      })
    _, ["my", ..] | Post, ["logout"] ->
      Some(case authorization(req, db) {
        Error(res) -> res
        Ok(session) -> account_action(req, db, config, session, path)
      })
    _, _ -> None
  }
}

type CredentialsPage {
  Login
  Register
}

fn form_error(message: String, id: String) -> String {
  "<p class='form-error' role='alert' id='"
  <> id
  <> "'>"
  <> icons.svg(icons.Alert)
  <> "<span>"
  <> render.escape(message)
  <> "</span></p>"
}

fn credentials_request_error(
  config: Config,
  page: CredentialsPage,
  response: WebResponse,
) -> WebResponse {
  let message = case response.status {
    403 ->
      "Origem ou formato do formulário não permitido. Abra o formulário no endereço configurado."
    _ -> "Não foi possível ler o formulário. Preencha os campos novamente."
  }
  // No user-supplied field is reflected when the request envelope is invalid.
  credentials_page(config, page, response.status, "", Some(message))
}

fn credentials_page(
  config: Config,
  page: CredentialsPage,
  status: Int,
  username: String,
  error: Option(String),
) -> WebResponse {
  let #(path, heading, icon, label, autocomplete) = case page {
    Login -> #(
      "/login",
      "Entrar",
      icons.Lock,
      "Área privada",
      "current-password",
    )
    Register -> #(
      "/register",
      "Criar conta",
      icons.User,
      "My PulseBeam",
      "new-password",
    )
  }
  let #(error_html, described_by, autofocus) = case error {
    Some(message) -> #(
      form_error(message, "credentials-error"),
      " aria-describedby='credentials-error'",
      " autofocus",
    )
    None -> #("", "", "")
  }
  let invite_input = case page, config.invite_only {
    Register, True ->
      "<label class='field'>Código do convite <input required type='password' name='invite' autocomplete='off' maxlength='64' spellcheck='false'></label>"
    _, _ -> ""
  }
  let aside = case page, config.registration_open, config.invite_only {
    Login, True, _ -> "<p><a href='/register'>Criar conta</a></p>"
    Login, _, True -> "<p><a href='/register'>Criar conta com convite</a></p>"
    Register, _, _ -> "<p><a href='/login'>Já tenho conta</a></p>"
    _, _, _ -> ""
  }
  render.html_for(
    config.status_enabled,
    status,
    heading,
    "<section class='card form-panel'><p class='eyebrow'>"
      <> icons.svg(icon)
      <> label
      <> "</p><h1>"
      <> heading
      <> "</h1>"
      <> error_html
      <> case status {
      403 ->
        "<p><a href='"
        <> render.escape(config.origin <> path)
        <> "'>Abrir formulário no endereço correto</a></p>"
      _ -> ""
    }
      <> "<form method='post' action='"
      <> path
      <> "'"
      <> described_by
      <> "><label class='field'>Usuário <input required name='username' autocomplete='username' maxlength='32' value='"
      <> render.escape(string.slice(username, 0, 64))
      <> "'></label><label class='field'>Senha <input required type='password' name='password' autocomplete='"
      <> autocomplete
      <> "'"
      <> described_by
      <> autofocus
      <> "></label>"
      <> invite_input
      <> "<button type='submit'>"
      <> heading
      <> "</button></form>"
      <> aside
      <> "</section>",
  )
}

fn account_action(
  req: WebRequest,
  db: pog.Connection,
  config: Config,
  session: Session,
  path: List(String),
) -> WebResponse {
  let user = accounts.session_user(session)
  case req.method, path {
    Get, ["my"] -> dashboard(db, session, config.status_enabled)
    Get, ["my", "new"] -> new_monitor(session, config.status_enabled, None)
    Get, ["my", raw] ->
      case service.service_id_from_string(raw) {
        Ok(id) ->
          case private_services.find_owned(db, user, id) {
            Ok(Some(found)) ->
              own_detail(db, session, found, config.status_enabled, None)
            Ok(None) -> error_response(404, "Serviço não encontrado.")
            Error(_) ->
              error_response(503, "Não foi possível consultar o serviço.")
          }
        Error(_) -> error_response(404, "Serviço não encontrado.")
      }
    Post, ["my", "new"] ->
      case protected_form(req, config, session) {
        Error(res) -> res
        Ok(form) ->
          case settings(form) {
            Ok(input) ->
              case
                private_services.create_owned(
                  db,
                  user,
                  input,
                  config.allowed_hosts,
                  config.post_hosts,
                )
              {
                Ok(_) -> redirect("/my")
                Error(error) ->
                  new_monitor(
                    session,
                    config.status_enabled,
                    Some(invalid_monitor(
                      form,
                      config,
                      monitor_error_status(error),
                      private_service_error(error, form),
                    )),
                  )
              }
            Error(_) ->
              new_monitor(
                session,
                config.status_enabled,
                Some(invalid_monitor(
                  form,
                  config,
                  400,
                  monitor_settings_error(form),
                )),
              )
          }
      }
    Post, ["my", "alerts", raw] if config.status_enabled ->
      case protected_form(req, config, session) {
        Error(res) -> res
        Ok(_) ->
          case int.parse(raw) {
            Ok(id) if id > 0 ->
              case incidents.mark_read(db, user.id, id) {
                Ok(_) -> redirect("/my")
                Error(_) -> error_response(404, "Alerta não encontrado.")
              }
            _ -> error_response(404, "Alerta não encontrado.")
          }
      }
    Post, ["my", raw] ->
      case protected_form(req, config, session) {
        Error(res) -> res
        Ok(form) ->
          case service.service_id_from_string(raw) {
            Error(_) -> error_response(404, "Serviço não encontrado.")
            Ok(id) ->
              case private_services.find_owned(db, user, id) {
                Ok(Some(found)) ->
                  case settings(form) {
                    Error(_) ->
                      own_detail(
                        db,
                        session,
                        found,
                        config.status_enabled,
                        Some(invalid_monitor(
                          form,
                          config,
                          400,
                          monitor_settings_error(form),
                        )),
                      )
                    Ok(input) ->
                      case
                        private_services.update_owned(
                          db,
                          user,
                          id,
                          input,
                          config.allowed_hosts,
                          config.post_hosts,
                        )
                      {
                        Ok(_) ->
                          redirect("/my/" <> service.service_id_to_string(id))
                        Error(error) ->
                          own_detail(
                            db,
                            session,
                            found,
                            config.status_enabled,
                            Some(invalid_monitor(
                              form,
                              config,
                              monitor_error_status(error),
                              private_service_error(error, form),
                            )),
                          )
                      }
                  }
                Ok(None) -> error_response(404, "Serviço não encontrado.")
                Error(_) ->
                  error_response(503, "Não foi possível consultar o serviço.")
              }
          }
      }
    Post, ["logout"] ->
      case protected_form(req, config, session) {
        Error(res) -> res
        Ok(_) ->
          case accounts.revoke(db, accounts.session_token(session)) {
            Ok(_) -> set_cookie(redirect("/"), config, "", 0)
            Error(_) ->
              error_response(503, "Não foi possível encerrar a sessão.")
          }
      }
    _, _ -> error_response(404, "Página não encontrada.")
  }
}

fn dashboard(
  db: pog.Connection,
  session: Session,
  status_enabled: Bool,
) -> WebResponse {
  let user = accounts.session_user(session)
  case
    private_services.list_owned(db, user),
    case status_enabled {
      True -> incidents.favorites(db, user.id)
      False -> Ok([])
    },
    case status_enabled {
      True -> incidents.alerts(db, user.id)
      False -> Ok([])
    }
  {
    Ok(services), Ok(favorites), Ok(alerts) -> {
      let follow =
        list.map(favorites, fn(fav) {
          "<li><a href='/status/"
          <> service.service_id_to_string(fav.service_id)
          <> "/incidents'>"
          <> render.escape(fav.service_name)
          <> icons.svg(icons.ArrowRight)
          <> "</a></li>"
        })
        |> string.concat
      let inbox =
        list.map(alerts, fn(alert) {
          let #(style, icon, state) = case alert.phase {
            incidents.BecameUnavailable -> #(
              "failed",
              icons.Alert,
              "ficou indisponível",
            )
            incidents.Recovered -> #(
              "recovered",
              icons.Check,
              "voltou a responder",
            )
          }
          let mark = case alert.read_at {
            None ->
              form_start("/my/alerts/" <> int.to_string(alert.id), session)
              <> "<button class='button-small'>"
              <> icons.svg(icons.Check)
              <> "Marcar como lido</button></form>"
            Some(_) -> "<small>Lido</small>"
          }
          "<li class='alert-item'><span class='alert-icon "
          <> style
          <> "'>"
          <> icons.svg(icon)
          <> "</span><p><strong>"
          <> render.escape(alert.service_name)
          <> "</strong> "
          <> state
          <> "<small>"
          <> render.escape(timestamp.to_http_date(alert.occurred_at))
          <> "</small></p>"
          <> mark
          <> "</li>"
        })
        |> string.concat
      let manage = case status_enabled, user.role {
        True, accounts.Admin ->
          "<a class='button' href='/admin'>Administração</a>"
        _, _ -> ""
      }
      render.html_for(
        status_enabled,
        200,
        "My PulseBeam",
        "<header class='page-intro'><div><p class='eyebrow'>"
          <> icons.svg(icons.Lock)
          <> "Área privada</p><h1>My PulseBeam</h1><p class='lead'>Conta: <strong>"
          <> render.escape(user.username)
          <> "</strong></p></div><div class='button-row'>"
          <> manage
          <> "<a class='button button-primary' href='/my/new'>"
          <> icons.svg(icons.Plus)
          <> "Adicionar serviço privado</a></div></header>"
          <> "<section class='card private-monitor-panel'>"
          <> render.section_title(
          icons.Server,
          "Serviços privados",
          "Endpoints visíveis só para você.",
        )
          <> private_monitor.dashboard(db, services, timestamp.system_time())
          <> "</section>"
          <> case status_enabled {
          True ->
            "<div class='dashboard-grid monitor-secondary'><section class='card'>"
            <> render.section_title(
              icons.Star,
              "Favoritos",
              "Serviços da página Status que você segue.",
            )
            <> list_or_empty(follow, "Nenhum serviço seguido.")
            <> "</section>"
          False -> ""
        }
          <> case status_enabled {
          True ->
            "<section class='card'>"
            <> render.section_title(
              icons.Bell,
              "Alertas",
              "Indisponibilidades e recuperações recentes.",
            )
            <> case inbox {
              "" -> "<p class='empty'>Nenhum alerta recente.</p>"
              rows -> "<ul class='alert-list'>" <> rows <> "</ul>"
            }
            <> "</section></div>"
          False -> ""
        }
          <> "<div class='button-row'>"
          <> form_start("/logout", session)
          <> "<button class='button-small'>"
          <> icons.svg(icons.Logout)
          <> "Sair</button></form></div>",
      )
    }
    _, _, _ -> error_response(503, "Não foi possível carregar seus dados.")
  }
}

fn list_or_empty(rows: String, message: String) -> String {
  case rows {
    "" -> "<p class='empty'>" <> render.escape(message) <> "</p>"
    _ -> "<ul class='link-list'>" <> rows <> "</ul>"
  }
}

fn own_detail(
  db: pog.Connection,
  session: Session,
  config: Service,
  status_enabled: Bool,
  edit_error: Option(MonitorError),
) -> WebResponse {
  let id = service.id(config)
  let at = timestamp.system_time()
  let #(status, draft, fallback_open, feedback, dialog_description) = case
    edit_error
  {
    Some(error) -> #(
      error.status,
      error.draft,
      " open data-edit-error",
      "<div tabindex='-1' autofocus data-monitor-error>"
        <> form_error(error.message, "service-edit-error")
        <> case error.status {
        503 ->
          "<p>Não foi possível confirmar a gravação. Consulte o serviço antes de reenviar.</p>"
        404 -> "<p>O serviço não está mais disponível. Volte ao painel.</p>"
        _ ->
          "<p>As alterações não foram salvas. Os dados anteriores continuam em uso.</p>"
      }
        <> retry_help()
        <> "</div>",
      " aria-describedby='service-edit-error'",
    )
    None -> #(200, saved_draft(config), "", "", "")
  }
  render.html_for(
    status_enabled,
    status,
    service.name(config),
    "<a class='backlink' href='/my'>"
      <> icons.svg(icons.ArrowLeft)
      <> "My PulseBeam</a><header class='page-intro'><div><p class='eyebrow'>"
      <> icons.svg(icons.Lock)
      <> "Serviço privado</p><h1>"
      <> render.escape(service.name(config))
      <> "</h1></div><button hidden class='service-edit-trigger' data-edit-trigger type='button' aria-haspopup='dialog' aria-controls='service-edit-dialog'>"
      <> icons.svg(icons.Edit)
      <> "Editar serviço</button></header>"
      <> private_monitor.detail(db, config, at)
      <> "<details class='card form-panel edit-fallback' data-edit-fallback"
      <> fallback_open
      <> "><summary class='button'>Editar serviço</summary><div data-edit-content>"
      <> "<p class='muted'>As alterações valem nas próximas verificações.</p>"
      <> feedback
      <> form_start("/my/" <> service.service_id_to_string(id), session)
      <> draft_inputs(draft)
      <> token_inputs(service.has_bearer_token(config))
      <> "<div class='button-row edit-actions'><button type='submit'>Salvar alterações</button>"
      <> "<button type='button' hidden data-edit-close>Cancelar</button></div></form></div></details>"
      <> "<dialog class='service-editor' id='service-edit-dialog' aria-labelledby='service-edit-title' data-edit-dialog"
      <> dialog_description
      <> "><h2 id='service-edit-title'>Editar serviço</h2></dialog>",
  )
}

fn select_option(value: String, selected: String) -> String {
  "<option value='"
  <> render.escape(value)
  <> "'"
  <> case value == selected {
    True -> " selected"
    False -> ""
  }
  <> ">"
  <> case value {
    "" -> "Padrão"
    _ -> render.escape(value)
  }
  <> "</option>"
}

fn request_inputs(config: service.RequestConfig) -> String {
  let methods =
    list.map(["GET", "HEAD", "POST"], fn(method) {
      select_option(method, config.method)
    })
    |> string.concat
  let types =
    list.map(
      [
        "",
        "application/json",
        "text/plain",
        "application/xml",
        "application/x-www-form-urlencoded",
      ],
      fn(value) { select_option(value, config.content_type) },
    )
    |> string.concat
  "<fieldset><legend>Requisição e validação</legend>"
  <> "<label class='field'>Método HTTP<select name='request_method'>"
  <> methods
  <> "</select></label>"
  <> "<label class='field'>Content-Type (somente POST)<select name='request_content_type'>"
  <> types
  <> "</select></label>"
  <> "<label class='field'>Payload (somente POST, até 8 KiB)<textarea name='request_payload' maxlength='8192'>"
  <> render.escape(config.payload)
  <> "</textarea></label>"
  <> "<label class='field'>Validação da resposta<select name='expected_body_mode' aria-describedby='response-validation-help'>"
  <> response_mode_option(
    "contains",
    config.expected_body_mode,
    "Trecho literal (opcional)",
  )
  <> response_mode_option(
    "json_fields",
    config.expected_body_mode,
    "Campos JSON",
  )
  <> "</select></label>"
  <> "<label class='field'>Conteúdo esperado (até 1 KiB)<textarea name='expected_body' maxlength='1024' aria-describedby='response-validation-help'>"
  <> render.escape(config.expected_body)
  <> "</textarea></label>"
  <> "<div id='response-validation-help'><p class='validation-help' data-literal-help>O corpo deve conter o trecho exato, incluindo espaços e maiúsculas. Deixe vazio para verificar apenas o código HTTP.</p>"
  <> "<p class='validation-help' data-json-help>Informe um objeto JSON com os campos obrigatórios, por exemplo: <code>{&quot;status&quot;:&quot;ok&quot;,&quot;database&quot;:{&quot;connected&quot;:true}}</code>. A ordem das propriedades e os espaços não importam. Campos extras em objetos são ignorados; arrays devem corresponder integralmente.</p></div>"
  <> "<p class='muted'>Não inclua credenciais no payload ou conteúdo esperado. Use a seção de autenticação. A validação do corpo usa respostas de até 64 KiB. HEAD verifica apenas o código HTTP. POST requer autorização do host pelo administrador.</p>"
  <> "<label><input type='checkbox' name='confirm_post'> Entendo que POST será repetido automaticamente e pode causar alterações. Use apenas endpoints de teste, sem efeitos indesejados.</label></fieldset>"
}

fn response_mode_option(
  value: String,
  selected: String,
  label: String,
) -> String {
  "<option value='"
  <> value
  <> "'"
  <> case value == selected {
    True -> " selected"
    False -> ""
  }
  <> ">"
  <> label
  <> "</option>"
}

fn monitor_settings_error(form: Form) -> String {
  let token = field(form, "bearer_token")
  let method = field(form, "request_method")
  let status = int.parse(field(form, "status"))
  let interval = int.parse(field(form, "interval"))
  case status, interval {
    Ok(code), _ if code >= 100 && code <= 599 -> {
      case interval {
        Ok(seconds) if seconds >= 30 && seconds <= 86_400 -> {
          case
            token != ""
            && {
              !bearer_token.valid_token(token)
              || field(form, "remove_bearer_token") == "on"
            }
          {
            True ->
              "Informe um Bearer Token válido, sem o prefixo Bearer, ou escolha remover o token salvo."
            False -> response_settings_error(form, method)
          }
        }
        _ -> "Informe um intervalo inteiro entre 30 e 86400 segundos."
      }
    }
    _, _ -> "Informe um código HTTP inteiro entre 100 e 599."
  }
}

fn response_settings_error(form: Form, method: String) -> String {
  case method, field(form, "confirm_post") {
    "POST", confirmation if confirmation != "on" ->
      "Confirme que o POST pode ser repetido automaticamente antes de salvar."
    "HEAD", _ ->
      "HEAD aceita apenas o código HTTP esperado, sem payload ou validação do corpo."
    _, _ ->
      case field(form, "expected_body_mode") {
        "json_fields" ->
          case json_fields.valid_expectation(field(form, "expected_body")) {
            False ->
              "Informe um objeto JSON válido, com chaves únicas, no campo Conteúdo esperado (até 1 KiB)."
            True ->
              "Verifique o método HTTP, Content-Type, payload (até 8 KiB) e conteúdo esperado (até 1 KiB)."
          }
        "contains" | "" ->
          "Verifique o método HTTP, Content-Type, payload (até 8 KiB) e conteúdo esperado (até 1 KiB)."
        _ -> "Selecione um modo válido de validação da resposta."
      }
  }
}

fn token_inputs(configured: Bool) -> String {
  "<details class='credential-options'"
  <> case configured {
    True -> " open"
    False -> ""
  }
  <> "><summary><span>Autenticação Bearer</span><small>"
  <> case configured, bearer_token.configured() {
    True, _ -> "Token configurado"
    False, True -> "Opcional"
    False, False -> "Não habilitada"
  }
  <> "</small></summary><fieldset class='credential-panel'><legend>Credencial</legend>"
  <> case configured {
    True ->
      "<p class='muted'>Token configurado. Deixe vazio para manter; informe um novo token para substituí-lo.</p>"
    False ->
      "<p class='muted'>Se a API exigir autenticação, informe o token sem o prefixo Bearer.</p>"
  }
  <> "<label class='field'>Bearer Token<input type='password' name='bearer_token' autocomplete='new-password' spellcheck='false' maxlength='4096' aria-describedby='bearer-help'"
  <> case bearer_token.configured() {
    True -> ""
    False -> " disabled"
  }
  <> "></label>"
  <> case bearer_token.configured() {
    True -> ""
    False ->
      "<p class='validation-help'>Chave de criptografia indisponível. Solicite a configuração ao administrador para usar esta opção.</p>"
  }
  <> case configured {
    True ->
      "<label><input type='checkbox' name='remove_bearer_token'> Remover o token salvo</label>"
    False -> ""
  }
  <> "<p id='bearer-help' class='validation-help'>O token fica criptografado e não será exibido novamente. O administrador precisa habilitar a chave de criptografia. Ao alterar a URL do endpoint, remova ou substitua o token. Use apenas credenciais com o menor privilégio necessário.</p></fieldset></details>"
}

fn private_service_error(error: private_services.Error, form: Form) -> String {
  case error {
    private_services.TokenTargetChanged ->
      "Para alterar a URL, remova ou substitua o token salvo."
    private_services.TokenKeyUnavailable ->
      "Chave de criptografia indisponível. Solicite a configuração ao administrador."
    private_services.EndpointNotAllowed ->
      case field(form, "request_method") {
        "POST" ->
          "A URL HTTPS precisa estar autorizada pelo administrador também para POST."
        _ -> "Informe uma URL HTTPS de um host autorizado pelo administrador."
      }
    private_services.InvalidSettings ->
      case
        string.byte_size(string.trim(field(form, "name"))) == 0
        || string.byte_size(field(form, "name")) > 120
      {
        True -> "Informe um nome de 1 a 120 bytes."
        False -> monitor_settings_error(form)
      }
    private_services.LimitReached -> "Limite de 25 serviços privados atingido."
    private_services.ActiveLimitReached ->
      "Limite de 64 serviços ativos atingido. Pause outro serviço ou salve este como pausado."
    private_services.DatabaseFailure ->
      "Não foi possível salvar agora. Tente novamente."
    private_services.NotFound -> "Serviço não encontrado."
  }
}

fn monitor_error_status(error: private_services.Error) -> Int {
  case error {
    private_services.DatabaseFailure -> 503
    private_services.ActiveLimitReached -> 409
    private_services.NotFound -> 404
    _ -> 400
  }
}
