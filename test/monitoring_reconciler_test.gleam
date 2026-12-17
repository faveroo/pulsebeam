import gleam/option.{Some}
import pulsebeam/monitoring/reconciler
import pulsebeam/service

pub fn disabled_active_service_is_planned_for_stop_test() {
  // Um serviço em execução foi desabilitado na configuração persistida.
  let assert Ok(monitored_service) =
    service.new("Example", "https://example.com", 200, 60, service.Private)

  let active_ids = [service.id(monitored_service)]
  let persisted_services = [service.disable(monitored_service)]

  let actions = reconciler.plan(active_ids, persisted_services)

  assert actions == [reconciler.Stop(service.id(monitored_service))]
}

pub fn changed_body_validation_mode_requires_runtime_replacement_test() {
  let assert Ok(initial) =
    service.new("Example", "https://example.com", 200, 60, service.Private)
  let assert Ok(literal) =
    service.with_request(
      initial,
      service.RequestConfig("GET", "", "", "{}", "contains"),
    )
  let assert Ok(structural) =
    service.with_request(
      initial,
      service.RequestConfig("GET", "", "", "{}", "json_fields"),
    )
  assert !reconciler.same_check_config(literal, structural)
}

pub fn changed_bearer_ciphertext_restarts_runtime_test() {
  let assert Ok(initial) =
    service.new("Example", "https://example.com", 200, 60, service.Private)
  let configured =
    service.with_bearer_token_ciphertext(initial, Some("v1:fixture"))
  assert !reconciler.same_check_config(initial, configured)
}
