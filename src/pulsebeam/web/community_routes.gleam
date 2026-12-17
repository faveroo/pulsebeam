import gleam/http.{Get, Post}
import gleam/http/request
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/string
import gleam/time/timestamp
import gleam/uri
import pog
import pulsebeam/bearer_token
import pulsebeam/infrastructure/postgres/accounts
import pulsebeam/infrastructure/postgres/catalog_admin
import pulsebeam/infrastructure/postgres/community_content_repository as social
import pulsebeam/infrastructure/postgres/incidents_repository as incidents
import pulsebeam/infrastructure/postgres/public_services
import pulsebeam/private_endpoint
import pulsebeam/repository/persistence_error
import pulsebeam/service
import pulsebeam/web/account_routes.{
  type Config, type WebRequest, type WebResponse, authorization, button_form,
  error_response, field, form_start, protected_form, redirect, settings,
  settings_inputs,
}
import pulsebeam/web/icons
import pulsebeam/web/render

pub fn handle(
  req: WebRequest,
  db: pog.Connection,
  config: Config,
) -> Option(WebResponse) {
  // Keep old links and form targets working alongside the new Status URLs.
  let path = case request.path_segments(req) {
    ["status", id, "incidents", ..rest] -> ["community", id, ..rest]
    other -> other
  }
  case req.method, path {
    Get, ["community", raw] ->
      Some(
        with_id(raw, fn(id) {
          public_thread(req, db, id, config.social_enabled)
        }),
      )
    Post, ["community", _, action]
      if !config.social_enabled && { action == "comment" || action == "report" }
    -> Some(error_response(404, "Página não encontrada."))
    Post, ["community", raw, action] ->
      Some(with_id(raw, fn(id) { write_thread(req, db, config, id, action) }))
    method, ["admin", ..tail] ->
      Some(case authorization(req, db) {
        Error(res) -> res
        Ok(session) ->
          case accounts.session_user(session).role {
            accounts.Member ->
              error_response(403, "Acesso de administração necessário.")
            accounts.Admin ->
              admin_action(req, db, config, session, method, tail)
          }
      })
    _, _ -> None
  }
}

fn with_id(raw, on_success) -> WebResponse {
  case service.service_id_from_string(raw) {
    Ok(id) -> on_success(id)
    Error(_) -> error_response(404, "Serviço não encontrado.")
  }
}

fn public_thread(
  req: WebRequest,
  db: pog.Connection,
  id: service.ServiceId,
  social_enabled: Bool,
) -> WebResponse {
  let raw = service.service_id_to_string(id)
  let base = "/status/" <> raw <> "/incidents"
  case social.public_thread(db, id), incidents.public_incidents(db, id) {
    Ok(thread), Ok(episodes) -> {
      let comments =
        list.map(thread.comments, fn(comment) {
          "<article class='comment'><strong>"
          <> render.escape(comment.author)
          <> "</strong> · "
          <> render.escape(timestamp.to_http_date(comment.created_at))
          <> "<p>"
          <> render.escape(comment.body)
          <> "</p></article>"
        })
        |> string.concat
      let history =
        list.map(episodes, fn(incident) {
          "<li>"
          <> render.escape(timestamp.to_http_date(incident.started_at))
          <> " — "
          <> case incident.recovered_at {
            Some(at) ->
              "recuperado " <> render.escape(timestamp.to_http_date(at))
            None -> "sem recuperação registrada"
          }
          <> "</li>"
        })
        |> string.concat
      let actions = case authorization(req, db) {
        Ok(session) ->
          case social_enabled {
            True ->
              form_start(base <> "/comment", session)
              <> "<label class='field'>Comentário <textarea required name='body' maxlength='1000'></textarea></label><button>Publicar</button></form>"
              <> button_form(base <> "/report", session, "Relatar falha")
            False -> ""
          }
          <> button_form(base <> "/favorite", session, "Seguir")
          <> button_form(base <> "/unfavorite", session, "Deixar de seguir")
        Error(_) ->
          "<p><a href='/login'>Entre para seguir este serviço.</a></p>"
      }
      render.html_for_area(
        True,
        render.PublicPortuguese,
        200,
        "Incidentes e acompanhamento",
        "<a class='backlink' href='/status/"
          <> raw
          <> "'>"
          <> icons.svg(icons.ArrowLeft)
          <> "Ver monitoramento</a><header class='page-intro'><div><p class='eyebrow'>"
          <> icons.svg(icons.Message)
          <> "Serviço público</p><h1>Incidentes e acompanhamento</h1></div></header>"
          <> "<div class='dashboard-grid'><section class='card'>"
          <> render.section_title(
          icons.Pulse,
          "Incidentes detectados",
          "Transições registradas pelo monitor.",
        )
          <> case history {
          "" -> "<p class='empty'>Nenhum incidente registrado.</p>"
          _ -> "<ul>" <> history <> "</ul>"
        }
          <> "</section>"
          <> case social_enabled {
          True ->
            "<section class='card'>"
            <> render.section_title(
              icons.Alert,
              "Relatos da comunidade",
              "Separados do estado técnico.",
            )
            <> "<p><strong>"
            <> int.to_string(thread.reports_last_day)
            <> "</strong> nas últimas 24h. Relatos não alteram o estado técnico.</p></section>"
          False -> ""
        }
          <> "</div><section class='card'>"
          <> case social_enabled {
          True ->
            render.section_title(
              icons.Message,
              "Comentários",
              "Discussão sobre o serviço.",
            )
            <> comments
          False ->
            render.section_title(
              icons.Star,
              "Acompanhar serviço",
              "Receba alertas na área privada.",
            )
        }
          <> "<div class='community-actions'>"
          <> actions
          <> "</div></section>",
      )
    }
    Error(social.NotFound), _ -> error_response(404, "Serviço não encontrado.")
    _, _ -> error_response(503, "Não foi possível carregar a comunidade.")
  }
}

fn write_thread(
  req: WebRequest,
  db: pog.Connection,
  config: Config,
  id: service.ServiceId,
  action: String,
) -> WebResponse {
  case authorization(req, db) {
    Error(res) -> res
    Ok(session) ->
      case protected_form(req, config, session) {
        Error(res) -> res
        Ok(form) -> {
          let actor = accounts.session_user(session).id
          let back =
            "/status/" <> service.service_id_to_string(id) <> "/incidents"
          case action {
            "comment" ->
              case social.add_comment(db, id, actor, field(form, "body")) {
                Ok(_) -> redirect(back)
                Error(error) -> social_error(error)
              }
            "report" ->
              case social.report_failure(db, id, actor) {
                Ok(_) -> redirect(back)
                Error(error) -> social_error(error)
              }
            "favorite" ->
              case incidents.favorite(db, actor, id) {
                Ok(_) -> redirect(back)
                Error(persistence_error.Conflict) ->
                  error_response(409, "Limite de 100 favoritos atingido.")
                Error(persistence_error.NotFound) ->
                  error_response(404, "Serviço não encontrado.")
                Error(_) ->
                  error_response(503, "Não foi possível salvar o favorito.")
              }
            "unfavorite" ->
              case incidents.unfavorite(db, actor, id) {
                Ok(_) -> redirect(back)
                Error(_) -> error_response(404, "Serviço não encontrado.")
              }
            _ -> error_response(404, "Página não encontrada.")
          }
        }
      }
  }
}

fn social_error(error: social.SocialError) -> WebResponse {
  case error {
    social.NotFound -> error_response(404, "Serviço ou item não encontrado.")
    social.Forbidden -> error_response(403, "Acesso não autorizado.")
    social.InvalidComment ->
      error_response(
        400,
        "O comentário precisa ter entre 1 e 1.000 caracteres.",
      )
    social.RateLimited ->
      error_response(429, "Aguarde antes de enviar novamente.")
    social.QueryFailed ->
      error_response(503, "Não foi possível executar a ação.")
  }
}

fn admin_action(
  req,
  db,
  config: Config,
  session,
  method,
  path: List(String),
) -> WebResponse {
  let actor = accounts.session_user(session).id
  case method, path {
    Get, [] -> admin_page(db, session, 1, config.social_enabled)
    Get, ["page", raw] ->
      case int.parse(raw) {
        Ok(page) if page >= 1 && page <= 500 ->
          admin_page(db, session, page, config.social_enabled)
        _ -> error_response(404, "Página não encontrada.")
      }
    Post, _ ->
      case protected_form(req, config, session) {
        Error(res) -> res
        Ok(form) ->
          case path {
            ["publish"] ->
              case settings(form) {
                Ok(input) ->
                  case
                    private_endpoint.allowed(input.url, config.allowed_hosts)
                    && input.request_config == service.default_request()
                    && input.token_action == bearer_token.KeepToken
                    && input.interval_seconds >= 30
                    && input.interval_seconds <= 86_400
                    && string.length(input.name) <= 100
                  {
                    False ->
                      error_response(
                        400,
                        "Host HTTPS ou configurações não autorizadas.",
                      )
                    True ->
                      case
                        service.new(
                          input.name,
                          canonical_url(input.url),
                          input.expected_status,
                          input.interval_seconds,
                          service.Community,
                        )
                      {
                        Ok(service) ->
                          case catalog_admin.publish(db, actor, service) {
                            Ok(_) -> redirect("/admin")
                            Error(catalog_admin.DuplicateUrl) ->
                              error_response(
                                409,
                                "URL já cadastrada ou publicação não autorizada.",
                              )
                            Error(catalog_admin.ActiveLimitReached) ->
                              error_response(
                                409,
                                "Limite de 64 serviços ativos atingido. Pause outro serviço antes de publicar.",
                              )
                            Error(_) ->
                              error_response(
                                503,
                                "Não foi possível publicar o serviço.",
                              )
                          }
                        Error(_) ->
                          error_response(400, "Configurações inválidas.")
                      }
                  }
                Error(_) -> error_response(400, "Configurações inválidas.")
              }
            ["services", raw, action] ->
              with_id(raw, fn(id) {
                let response = case action {
                  "enable" -> catalog_admin.set_enabled(db, actor, id, True)
                  "disable" -> catalog_admin.set_enabled(db, actor, id, False)
                  "archive" -> catalog_admin.archive(db, actor, id)
                  _ -> Error(catalog_admin.DeniedOrMissing)
                }
                case response {
                  Ok(_) -> redirect("/admin")
                  Error(catalog_admin.ActiveLimitReached) ->
                    error_response(
                      409,
                      "Limite de 64 serviços ativos atingido. Pause outro serviço antes de ativar.",
                    )
                  Error(_) ->
                    error_response(
                      404,
                      "Serviço não encontrado ou ação não autorizada.",
                    )
                }
              })
            ["hide", "comment", raw] if config.social_enabled ->
              case social.hide_comment(db, actor, raw) {
                Ok(_) -> redirect("/admin")
                Error(error) -> social_error(error)
              }
            ["hide", "report", raw] if config.social_enabled ->
              case social.hide_report(db, actor, raw) {
                Ok(_) -> redirect("/admin")
                Error(error) -> social_error(error)
              }
            _ -> error_response(404, "Página não encontrada.")
          }
      }
    _, _ -> error_response(404, "Página não encontrada.")
  }
}

fn canonical_url(value: String) -> String {
  case uri.parse(string.trim(value)) {
    Ok(url) ->
      uri.to_string(
        uri.Uri(
          ..url,
          host: option.map(url.host, string.lowercase),
          port: None,
          path: case url.path {
            "" -> "/"
            path -> path
          },
        ),
      )
    Error(_) -> value
  }
}

fn admin_page(db, session, page, social_enabled) -> WebResponse {
  let actor = accounts.session_user(session).id
  case
    public_services.catalog(db, page, timestamp.system_time()),
    case social_enabled {
      True -> social.moderation_queue(db, actor)
      False -> Ok([])
    }
  {
    Ok(catalog), Ok(queue) -> {
      let rows =
        list.map(catalog.services, fn(item) {
          let base = "/admin/services/" <> item.id
          let action = case item.enabled {
            True -> button_form(base <> "/disable", session, "Pausar")
            False -> button_form(base <> "/enable", session, "Retomar")
          }
          "<li>"
          <> render.escape(item.name)
          <> action
          <> button_form(
            base <> "/archive",
            session,
            "Remover do catálogo sem excluir histórico",
          )
          <> "</li>"
        })
        |> string.concat
      let content =
        list.map(queue, fn(item) {
          let kind = case item.kind {
            social.CommentContent -> "comment"
            social.FailureReportContent -> "report"
          }
          "<li>"
          <> render.escape(item.author)
          <> " · "
          <> case item.body {
            Some(body) -> render.escape(body)
            None -> "Relato de falha"
          }
          <> button_form(
            "/admin/hide/" <> kind <> "/" <> item.id,
            session,
            "Ocultar",
          )
          <> "</li>"
        })
        |> string.concat
      let pages = case page > 1, catalog.more {
        False, False -> ""
        True, False -> admin_link(page - 1, "Anterior")
        False, True -> admin_link(page + 1, "Próxima")
        True, True ->
          admin_link(page - 1, "Anterior")
          <> " "
          <> admin_link(page + 1, "Próxima")
      }
      render.html_for_area(
        True,
        render.PublicPortuguese,
        200,
        "Administração",
        "<h1>Administração</h1><h2>Publicar serviço</h2>"
          <> form_start("/admin/publish", session)
          <> settings_inputs("", "", 200, 60, True)
          <> "<button>Publicar</button></form><h2>Catálogo</h2><ul>"
          <> rows
          <> "</ul>"
          <> pages
          <> case social_enabled {
          True -> "<h2>Moderação</h2><ul>" <> content <> "</ul>"
          False -> ""
        },
      )
    }
    _, _ -> error_response(503, "Não foi possível carregar a administração.")
  }
}

fn admin_link(page, title) -> String {
  "<a href='/admin/page/" <> int.to_string(page) <> "'>" <> title <> "</a>"
}
