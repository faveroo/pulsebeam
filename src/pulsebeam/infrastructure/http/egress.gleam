import envoy
import gleam/option.{Some}
import gleam/result
import gleam/string
import gleam/uri

/// Resolve a previously approved exact DNS host to one pinned address.
/// Check both address families; any unapproved answer blocks the entire request.
/// The HTTP transport must connect to this literal, not resolve the host again.
pub fn resolve(url: String) -> Result(String, Nil) {
  case uri.parse(url) {
    Ok(uri.Uri(host: Some(host), ..)) ->
      resolve_host(string.lowercase(host), configured_private_cidrs())
    _ -> Error(Nil)
  }
}

fn configured_private_cidrs() -> String {
  envoy.get("PULSEBEAM_MANAGED_PRIVATE_CIDRS")
  |> result.unwrap("")
}

@external(erlang, "pulsebeam_egress_ffi", "resolve_host")
fn resolve_host(host: String, cidrs: String) -> Result(String, Nil)

/// Pure policy entry point for synthetic address fixtures. The resolver uses
/// the identical implementation. Returns a canonical literal or fails closed.
@external(erlang, "pulsebeam_egress_ffi", "validate_addresses")
pub fn validate_addresses(
  addresses: List(String),
  cidrs: String,
) -> Result(String, Nil)
