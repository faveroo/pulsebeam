import gleam/dict
import gleam/list
import pulsebeam/service

/// Ação necessária para aproximar os runtimes ativos do estado persistido.
pub type Action {
  Stop(service.ServiceId)
}

/// Planeja paradas de serviços desabilitados que ainda possuem runtime ativo.
///
/// Esta função é pura: não acessa o banco e não envia mensagens a processos.
pub fn plan(
  active_service_ids: List(service.ServiceId),
  persisted_services: List(service.Service),
) -> List(Action) {
  persisted_services
  |> list.filter(fn(monitored_service) {
    !service.is_enabled(monitored_service)
    && list.contains(active_service_ids, service.id(monitored_service))
  })
  |> list.map(fn(monitored_service) { Stop(service.id(monitored_service)) })
}

/// The desired runtime set is the enabled subset of a successful snapshot.
/// Configuration changes that affect checks replace the running pipeline.
pub fn desired(
  persisted: List(service.Service),
) -> dict.Dict(service.ServiceId, service.Service) {
  persisted
  |> list.filter(service.is_enabled)
  |> list.map(fn(config) { #(service.id(config), config) })
  |> dict.from_list
}

pub fn same_check_config(a: service.Service, b: service.Service) -> Bool {
  service.url(a) == service.url(b)
  && service.expected_status(a) == service.expected_status(b)
  && service.request_config(a) == service.request_config(b)
  && service.bearer_token_ciphertext(a) == service.bearer_token_ciphertext(b)
  && service.is_managed(a) == service.is_managed(b)
  && service.interval_seconds(a) == service.interval_seconds(b)
}
