import envoy
import gleam/result

pub type TokenAction {
  KeepToken
  RemoveToken
  ReplaceToken(String)
}

/// Opaque operating key. Callers must obtain it from an operator secret.
pub opaque type Key {
  Key(BitArray)
}

@external(erlang, "pulsebeam_bearer_ffi", "decode_key")
fn decode_key(hex: String) -> Result(BitArray, Nil)

pub fn key_from_hex(hex: String) -> Result(Key, Nil) {
  decode_key(hex) |> result.map(Key)
}

pub fn configured_key() -> Result(Key, Nil) {
  envoy.get("PULSEBEAM_TOKEN_KEY") |> result.try(key_from_hex)
}

pub fn configured() -> Bool {
  case configured_key() {
    Ok(_) -> True
    Error(_) -> False
  }
}

/// Strict RFC 6750 bearer alphabet, with trailing padding only.
@external(erlang, "pulsebeam_bearer_ffi", "valid_token")
pub fn valid_token(token: String) -> Bool

@external(erlang, "pulsebeam_bearer_ffi", "seal")
fn seal_bytes(
  key: BitArray,
  target: String,
  id: String,
  token: String,
) -> Result(String, Nil)

@external(erlang, "pulsebeam_bearer_ffi", "open")
fn open_bytes(
  key: BitArray,
  target: String,
  id: String,
  ciphertext: String,
) -> Result(String, Nil)

/// Never accepts or returns a plaintext-bearing Service. AAD binds the exact
/// persisted URL and service ID, so a ciphertext cannot move between targets.
pub fn seal(
  key: Key,
  target: String,
  id: String,
  token: String,
) -> Result(String, Nil) {
  let Key(bytes) = key
  seal_bytes(bytes, target, id, token)
}

pub fn open(
  key: Key,
  target: String,
  id: String,
  ciphertext: String,
) -> Result(String, Nil) {
  let Key(bytes) = key
  open_bytes(bytes, target, id, ciphertext)
}
