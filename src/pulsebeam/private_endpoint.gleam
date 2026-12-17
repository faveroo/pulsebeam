import envoy
import gleam/list
import gleam/option.{None, Some}
import gleam/result
import gleam/string
import gleam/uri

/// Operator-managed exact DNS allowlist. Empty always denies web-managed URLs.
/// HTTPS:443 only; IP literals, wildcard domains, credentials and URL queries
/// are deliberately unsupported. The connector must disable redirects and
/// the monitor should be subject to network-level egress restrictions.
pub fn allowed(url: String, configured_hosts: List(String)) -> Bool {
  let clean_url =
    string.starts_with(url, "https://")
    && string.byte_size(url) <= 2048
    && list.all(string.to_graphemes(url), fn(c) {
      string.contains(
        "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789:/-._~!$&'()*+,;=%",
        c,
      )
    })
  case clean_url, uri.parse(url) {
    True,
      Ok(uri.Uri(
        scheme: Some("https"),
        host: Some(host),
        userinfo: None,
        port:,
        query: None,
        fragment: None,
        ..,
      ))
    -> {
      let host = string.lowercase(host)
      valid_dns(host)
      && { port == None || port == Some(443) }
      && list.any(configured_hosts, fn(configured) {
        host == string.lowercase(string.trim(configured))
      })
    }
    _, _ -> False
  }
}

fn valid_dns(host: String) -> Bool {
  let labels = string.split(host, ".")
  case list.reverse(labels) {
    [tld, _, ..] ->
      list.any(string.to_graphemes(tld), fn(c) {
        string.contains("abcdefghijklmnopqrstuvwxyz", c)
      })
      && string.byte_size(host) <= 253
      && list.all(labels, valid_label)
    _ -> False
  }
}

fn valid_label(label: String) -> Bool {
  let length = string.byte_size(label)
  length >= 1
  && length <= 63
  && !string.starts_with(label, "-")
  && !string.ends_with(label, "-")
  && list.all(string.to_graphemes(label), fn(c) {
    string.contains("abcdefghijklmnopqrstuvwxyz0123456789-", c)
  })
}

/// Parse a comma-separated exact hostname list from the process environment.
pub fn configured_hosts(variable: String) -> List(String) {
  string.split(result.unwrap(envoy.get(variable), ""), ",")
  |> list.map(string.trim)
  |> list.filter(fn(host) { host != "" })
}

/// Recurring POST needs a distinct explicit operator opt-in.
pub fn post_allowed(
  url: String,
  managed: List(String),
  post_hosts: List(String),
) -> Bool {
  allowed(url, managed) && allowed(url, post_hosts)
}
