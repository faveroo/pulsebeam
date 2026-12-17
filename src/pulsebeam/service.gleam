import gleam/option.{type Option, None, Some}
import gleam/string
import pulsebeam/json_fields
import youid/uuid

pub type Visibility {
  Community
  Private
}

pub type ServiceError {
  InvalidRequestConfig
  InvalidName
  InvalidUrl
  InvalidExpectedStatus
  InvalidIntervalSeconds
}

pub type ServiceIdError {
  InvalidServiceId
}

pub type RequestConfig {
  RequestConfig(
    method: String,
    payload: String,
    content_type: String,
    expected_body: String,
    expected_body_mode: String,
  )
}

pub fn default_request() -> RequestConfig {
  RequestConfig("GET", "", "", "", "contains")
}

pub fn valid_request(config: RequestConfig) -> Bool {
  let RequestConfig(
    method,
    payload,
    content_type,
    expected_body,
    expected_body_mode,
  ) = config
  { method == "GET" || method == "HEAD" || method == "POST" }
  && { method == "POST" || { payload == "" && content_type == "" } }
  && {
    method != "HEAD"
    || { expected_body == "" && expected_body_mode == "contains" }
  }
  && string.byte_size(payload) <= 8192
  && string.byte_size(expected_body) <= 1024
  && case expected_body_mode {
    "contains" -> True
    "json_fields" -> json_fields.valid_expectation(expected_body)
    _ -> False
  }
  && {
    content_type == ""
    || content_type == "application/json"
    || content_type == "text/plain"
    || content_type == "application/xml"
    || content_type == "application/x-www-form-urlencoded"
  }
  && !string.contains(payload, "\u{0000}")
  && !string.contains(expected_body, "\u{0000}")
}

pub fn with_request(
  config: Service,
  http: RequestConfig,
) -> Result(Service, ServiceError) {
  case valid_request(http) {
    True -> Ok(Service(..config, request_config: http))
    False -> Error(InvalidRequestConfig)
  }
}

pub fn request_config(config: Service) -> RequestConfig {
  config.request_config
}

pub opaque type Service {
  Service(
    id: ServiceId,
    name: String,
    url: String,
    expected_status: Int,
    interval_seconds: Int,
    enabled: Bool,
    visibility: Visibility,
    request_config: RequestConfig,
    bearer_token_ciphertext: Option(String),
    managed: Bool,
  )
}

pub opaque type ServiceId {
  ServiceId(String)
}

pub fn new(
  name: String,
  url: String,
  expected_status: Int,
  interval_seconds: Int,
  visibility: Visibility,
) -> Result(Service, ServiceError) {
  let name = string.trim(name)
  let url = string.trim(url)
  let valid_url = valid_url(url)

  let id = generate_id()

  case
    name == "",
    interval_seconds <= 0,
    expected_status < 100 || expected_status > 599,
    !valid_url
  {
    True, _, _, _ -> Error(InvalidName)
    _, True, _, _ -> Error(InvalidIntervalSeconds)
    _, _, True, _ -> Error(InvalidExpectedStatus)
    _, _, _, True -> Error(InvalidUrl)
    False, False, False, False ->
      Ok(Service(
        id,
        name,
        url,
        expected_status,
        interval_seconds,
        True,
        visibility,
        default_request(),
        None,
        False,
      ))
  }
}

pub fn reconstitute(
  id: ServiceId,
  name: String,
  url: String,
  expected_status: Int,
  interval_seconds: Int,
  enabled: Bool,
  visibility: Visibility,
) -> Result(Service, ServiceError) {
  let name = string.trim(name)
  let url = string.trim(url)
  let valid_url = valid_url(url)

  case
    name == "",
    interval_seconds <= 0,
    expected_status < 100 || expected_status > 599,
    !valid_url
  {
    True, _, _, _ -> Error(InvalidName)
    _, True, _, _ -> Error(InvalidIntervalSeconds)
    _, _, True, _ -> Error(InvalidExpectedStatus)
    _, _, _, True -> Error(InvalidUrl)
    False, False, False, False ->
      Ok(Service(
        id: id,
        name: name,
        url: url,
        expected_status: expected_status,
        interval_seconds: interval_seconds,
        enabled: enabled,
        visibility: visibility,
        request_config: default_request(),
        bearer_token_ciphertext: None,
        managed: False,
      ))
  }
}

fn valid_url(url: String) -> Bool {
  string.starts_with(url, "http://") || string.starts_with(url, "https://")
}

pub fn id(service: Service) -> ServiceId {
  service.id
}

pub fn name(service: Service) -> String {
  service.name
}

pub fn url(service: Service) -> String {
  service.url
}

pub fn expected_status(service: Service) -> Int {
  service.expected_status
}

pub fn interval_seconds(service: Service) -> Int {
  service.interval_seconds
}

pub fn is_enabled(service: Service) -> Bool {
  service.enabled
}

pub fn visibility(service: Service) -> Visibility {
  service.visibility
}

pub fn disable(service: Service) -> Service {
  case service.enabled {
    True -> Service(..service, enabled: False)
    False -> service
  }
}

pub fn enable(service: Service) -> Service {
  case service.enabled {
    True -> service
    False -> Service(..service, enabled: True)
  }
}

pub fn service_id_from_string(
  value: String,
) -> Result(ServiceId, ServiceIdError) {
  case uuid.from_string(value) {
    Ok(id) -> id |> uuid.to_string |> ServiceId |> Ok

    Error(_) -> Error(InvalidServiceId)
  }
}

pub fn service_id_to_string(id: ServiceId) -> String {
  let ServiceId(value) = id
  value
}

fn generate_id() -> ServiceId {
  uuid.v7()
  |> uuid.to_string
  |> ServiceId
}

/// Ciphertext only; never use this field when rendering a service.
pub fn bearer_token_ciphertext(config: Service) -> Option(String) {
  config.bearer_token_ciphertext
}

/// Web-managed configuration must satisfy runtime egress policy.
pub fn is_managed(config: Service) -> Bool {
  config.managed
}

/// Server-controlled provenance; never set from submitted form data.
pub fn with_managed(config: Service, managed: Bool) -> Service {
  Service(..config, managed:)
}

pub fn has_bearer_token(config: Service) -> Bool {
  case config.bearer_token_ciphertext {
    Some(_) -> True
    None -> False
  }
}

/// Repository hydration only. The authorization check validates and
/// decrypts this value before the transport may initiate a request.
pub fn with_bearer_token_ciphertext(
  config: Service,
  sealed: Option(String),
) -> Service {
  Service(..config, bearer_token_ciphertext: sealed)
}
