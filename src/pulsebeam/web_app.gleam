import envoy
import gleam/erlang/process
import gleam/int
import gleam/io
import gleam/option.{None, Some}
import gleam/result
import gleam/uri
import pulsebeam/cli_args
import pulsebeam/infrastructure/postgres/accounts
import pulsebeam/infrastructure/postgres/connection
import pulsebeam/private_endpoint
import pulsebeam/web
import pulsebeam/web/account_routes.{type Config, Config}
import pulsebeam/web/community_routes
import pulsebeam/web/status_config

fn config() -> Result(Config, Nil) {
  use base <- result.try(envoy.get("PULSEBEAM_WEB_ORIGIN"))
  use parsed <- result.try(uri.parse(base))
  use origin <- result.try(uri.origin(parsed))
  let invited = invite_only()
  case origin == base, parsed.scheme, parsed.host, invited {
    True, Some("https"), Some(_), _ -> Ok(settings(origin, True))
    True, Some("http"), Some(host), False
      if host == "127.0.0.1" || host == "localhost"
    -> Ok(settings(origin, False))
    _, _, _, _ -> Error(Nil)
  }
}

fn invite_only() -> Bool {
  envoy.get("PULSEBEAM_INVITE_ONLY") == Ok("true")
}

fn settings(origin, secure) -> Config {
  Config(
    origin,
    secure,
    False,
    envoy.get("PULSEBEAM_STATUS_SOCIAL_ENABLED") == Ok("true"),
    !invite_only() && envoy.get("PULSEBEAM_REGISTRATION_OPEN") == Ok("true"),
    invite_only(),
    private_endpoint.configured_hosts("PULSEBEAM_MANAGED_HOSTS"),
    private_endpoint.configured_hosts("PULSEBEAM_POST_HOSTS"),
  )
}

pub fn main() -> Nil {
  case envoy.get("PULSEBEAM_HOSTED_ORIGIN") {
    Ok(legacy) if legacy != "" ->
      cli_args.fail(
        "Perfil antigo removido. Configure PULSEBEAM_WEB_ORIGIN, PULSEBEAM_STATUS_ENABLED e as opções de cadastro explicitamente; remova PULSEBEAM_HOSTED_ORIGIN.",
      )
    _ -> run()
  }
}

fn run() -> Nil {
  let host = result.unwrap(envoy.get("PULSEBEAM_WEB_BIND"), "127.0.0.1")
  let port = int.parse(result.unwrap(envoy.get("PULSEBEAM_WEB_PORT"), "8080"))
  case config(), envoy.get("PULSEBEAM_WEB_DATABASE_URL"), port {
    Ok(config), Ok(url), Ok(port) if port > 0 && port <= 65_535 ->
      case connection.start(process.new_name("pulsebeam_platform"), url) {
        Error(_) -> cli_args.fail("Conexão da plataforma indisponível.")
        Ok(db) -> {
          let config =
            Config(..config, status_enabled: status_config.enabled(db))
          case
            web.start_with(
              db,
              host,
              port,
              config.status_enabled,
              fn(req, database) {
                case account_routes.handle(req, database, config) {
                  Some(res) -> Some(res)
                  None if config.status_enabled ->
                    community_routes.handle(req, database, config)
                  None -> None
                }
              },
              web.monthly_health,
            )
          {
            Error(_) -> cli_args.fail("Não foi possível iniciar a interface.")
            Ok(_) -> {
              let _ = process.spawn_unlinked(fn() { prune_sessions(db) })
              process.sleep_forever()
            }
          }
        }
      }
    _, _, _ ->
      cli_args.fail(
        "Configure PULSEBEAM_WEB_DATABASE_URL, porta válida e PULSEBEAM_WEB_ORIGIN HTTPS (HTTP loopback só é permitido sem cadastro por convite).",
      )
  }
}

fn prune_sessions(db) -> Nil {
  case accounts.prune_expired(db) {
    Ok(_) -> Nil
    Error(_) ->
      io.println_error("Não foi possível expirar sessões do PulseBeam.")
  }
  process.sleep(3_600_000)
  prune_sessions(db)
}
