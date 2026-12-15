import gleam/bit_array
import gleam/float
import gleam/http.{Get, Post}
import gleam/http/request.{type Request}
import gleam/http/response.{type Response}
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/string
import gleam/time/duration
import gleam/time/timestamp
import gleam/uri
import mist
import pog
import pulsebeam/infrastructure/postgres/accounts.{type Session}
import pulsebeam/infrastructure/postgres/incidents_repository as incidents
import pulsebeam/infrastructure/postgres/metrics_repository
import pulsebeam/infrastructure/postgres/private_services.{
  type Settings, Settings,
}
import pulsebeam/infrastructure/postgres/service_check_repository as check_repository
import pulsebeam/service.{type Service}
import pulsebeam/service_check
import pulsebeam/uptime
import pulsebeam/web/icons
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
    True, Ok(bytes) if bytes > 0 && bytes <= 8192 ->
      case mist.read_body(req, max_body_limit: 8192) {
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
  Ok(Settings(
    field(form, "name"),
    field(form, "url"),
    status,
    interval,
    field(form, "enabled") == "on",
  ))
}

pub fn settings_inputs(
  name: String,
  url: String,
  status: Int,
  interval: Int,
  enabled: Bool,
) -> String {
  let checked = case enabled {
    True -> " checked"
    False -> ""
  }
  input("name", "Nome", name)
  <> input("url", "URL HTTPS", url)
  <> input("status", "HTTP esperado", int.to_string(status))
  <> input("interval", "Intervalo (s)", int.to_string(interval))
  <> "<label><input type='checkbox' name='enabled'"
  <> checked
  <> "> Monitorar</label><br>"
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
    Get, ["my", "new"] ->
      render.html_for(
        config.status_enabled,
        200,
        "Novo serviço privado",
        "<a class='backlink' href='/my'>"
          <> icons.svg(icons.ArrowLeft)
          <> "My PulseBeam</a><section class='card form-panel'>"
          <> render.section_title(
          icons.Plus,
          "Novo serviço privado",
          "Somente você poderá ver o histórico.",
        )
          <> form_start("/my/new", session)
          <> settings_inputs("", "", 200, 60, True)
          <> "<button type='submit'>Criar</button></form></section>",
      )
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
                )
              {
                Ok(_) -> redirect("/my")
                Error(_) ->
                  error_response(
                    400,
                    "Serviço inválido, limite atingido ou host não autorizado.",
                  )
              }
            Error(_) ->
              error_response(400, "Verifique a configuração do serviço.")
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
                        Some(
                          "Verifique o código HTTP e o intervalo do serviço.",
                        ),
                      )
                    Ok(input) ->
                      case
                        private_services.update_owned(
                          db,
                          user,
                          id,
                          input,
                          config.allowed_hosts,
                        )
                      {
                        Ok(_) ->
                          redirect("/my/" <> service.service_id_to_string(id))
                        Error(_) ->
                          own_detail(
                            db,
                            session,
                            found,
                            config.status_enabled,
                            Some(
                              "Há uma configuração inválida ou o host não está autorizado. Os dados salvos foram mantidos.",
                            ),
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
      let owned =
        list.map(services, fn(found) {
          "<li><a href='/my/"
          <> service.service_id_to_string(service.id(found))
          <> "'>"
          <> render.escape(service.name(found))
          <> icons.svg(icons.ArrowRight)
          <> "</a></li>"
        })
        |> string.concat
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
          <> "<div class='dashboard-grid'><section class='card'>"
          <> render.section_title(
          icons.Server,
          "Serviços privados",
          "Endpoints visíveis só para você.",
        )
          <> list_or_empty(owned, "Nenhum serviço privado cadastrado.")
          <> "</section>"
          <> case status_enabled {
          True ->
            "<section class='card'>"
            <> render.section_title(
              icons.Star,
              "Favoritos",
              "Serviços da página Status que você segue.",
            )
            <> list_or_empty(follow, "Você ainda não segue nenhum serviço.")
            <> "</section>"
          False -> ""
        }
          <> "</div>"
          <> case status_enabled {
          True ->
            "<section class='card'>"
            <> render.section_title(
              icons.Bell,
              "Alertas",
              "Indisponibilidades e recuperações recentes.",
            )
            <> case inbox {
              "" -> "<p class='empty'>Nenhum alerta por enquanto.</p>"
              rows -> "<ul class='alert-list'>" <> rows <> "</ul>"
            }
            <> "</section>"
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
  edit_error: Option(String),
) -> WebResponse {
  let id = service.id(config)
  let at = timestamp.system_time()
  let report = case
    metrics_repository.summarize(db, id, uptime.Last24Hours, at)
  {
    Ok(summary) -> {
      let latency = case summary.average_latency_ms {
        Some(value) -> float.to_string(value) <> " ms"
        None -> "N/A"
      }
      let available = case summary.uptime {
        uptime.Available(value) -> float.to_string(value) <> "%"
        uptime.NotAvailable -> "N/A"
      }
      "<p>Últimas 24h: "
      <> int.to_string(summary.total_checks)
      <> " verificações, disponibilidade "
      <> available
      <> ", latência "
      <> latency
      <> ".</p>"
    }
    Error(_) -> "<p>Métricas indisponíveis.</p>"
  }
  let #(status, fallback_open, feedback, dialog_description) = case edit_error {
    Some(message) -> #(
      400,
      " open data-edit-error",
      form_error(message, "service-edit-error"),
      " aria-describedby='service-edit-error'",
    )
    None -> #(200, "", "", "")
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
      <> "Editar serviço</button></header><section class='card'>"
      <> render.section_title(
      icons.Activity,
      "Monitoramento",
      "Métricas e histórico das últimas 24 horas",
    )
      <> report
      <> "<div class='table-wrap' tabindex='0' role='region' aria-label='Histórico privado'>"
      <> private_history(db, id, at)
      <> "</div></section><details class='card form-panel edit-fallback' data-edit-fallback"
      <> fallback_open
      <> "><summary class='button'>Editar serviço</summary><div data-edit-content>"
      <> "<p class='muted'>As alterações valem nas próximas verificações.</p>"
      <> feedback
      <> form_start("/my/" <> service.service_id_to_string(id), session)
      <> settings_inputs(
      service.name(config),
      service.url(config),
      service.expected_status(config),
      service.interval_seconds(config),
      service.is_enabled(config),
    )
      <> "<div class='button-row edit-actions'><button type='submit'>Salvar alterações</button>"
      <> "<button type='button' hidden data-edit-close>Cancelar</button></div></form></div></details>"
      <> "<dialog class='service-editor' id='service-edit-dialog' aria-labelledby='service-edit-title' data-edit-dialog"
      <> dialog_description
      <> "><h2 id='service-edit-title'>Editar serviço</h2></dialog>",
  )
}

fn private_history(db, id, at) -> String {
  case
    check_repository.between_limited(
      db,
      id,
      timestamp.subtract(at, duration.hours(24)),
      at,
      Some(30),
    )
  {
    Ok([]) -> "<p>Sem verificações nas últimas 24 horas.</p>"
    Ok(rows) -> {
      let cells =
        list.map(rows, fn(row) {
          let http = case row.outcome {
            service_check.HttpResponse(code) -> int.to_string(code)
            service_check.Failure(_) -> "sem resposta HTTP"
          }
          "<tr><td>"
          <> render.escape(timestamp.to_http_date(row.checked_at))
          <> "</td><td>"
          <> state_label(row.status)
          <> "</td><td>"
          <> http
          <> "</td></tr>"
        })
        |> string.concat
      let summary = case rows {
        [row, ..] ->
          "<p>Estado na última verificação: "
          <> state_label(row.status)
          <> "</p>"
        [] -> ""
      }
      summary
      <> "<table><caption>Últimas verificações (até 30)</caption><thead><tr><th scope='col'>Horário UTC</th><th scope='col'>Estado</th><th scope='col'>HTTP</th></tr></thead><tbody>"
      <> cells
      <> "</tbody></table>"
    }
    Error(_) -> "<p>Histórico indisponível.</p>"
  }
}

fn state_label(status: service_check.CheckStatus) -> String {
  case status {
    service_check.Up -> "UP"
    service_check.Down -> "DOWN"
  }
}
