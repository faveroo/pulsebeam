import gleam/string
import pulsebeam/bearer_token

const test_key =
  "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"

const other_key =
  "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"

pub fn bearer_alphabet_and_key_checks_test() {
  assert bearer_token.valid_token("eyJhbGciOi.test-123_~+/==")
  assert !bearer_token.valid_token("")
  assert !bearer_token.valid_token("hello world")
  assert !bearer_token.valid_token("hello\r\nX-Evil: x")
  assert !bearer_token.valid_token("á")
  assert !bearer_token.valid_token("a=b")
  assert !bearer_token.valid_token("=")
  assert bearer_token.valid_token(string.repeat("x", 4096))
  assert !bearer_token.valid_token(string.repeat("x", 4097))
  assert bearer_token.key_from_hex("") == Error(Nil)
  assert bearer_token.key_from_hex(string.repeat("g", 64)) == Error(Nil)
  assert bearer_token.key_from_hex(string.repeat("a", 63)) == Error(Nil)
}

pub fn aes_gcm_randomized_target_bound_ciphertext_test() {
  let assert Ok(key) = bearer_token.key_from_hex(test_key)
  let assert Ok(other) = bearer_token.key_from_hex(other_key)
  let target = "https://example.com/private"
  let token = "synthetic.token-123"
  let id = "id-fixture"
  let assert Ok(first) = bearer_token.seal(key, target, id, token)
  let assert Ok(second) = bearer_token.seal(key, target, id, token)
  assert first != second
  assert !string.contains(first, token)
  assert bearer_token.open(key, target, id, first) == Ok(token)
  assert bearer_token.open(key, target, id, second) == Ok(token)
  assert bearer_token.open(other, target, id, first) == Error(Nil)
  assert bearer_token.open(key, target <> "2", id, first) == Error(Nil)
  assert bearer_token.open(key, target, "different-service-id", first)
    == Error(Nil)
  assert bearer_token.open(key, target, id, "v1:invalid") == Error(Nil)
  let prefix = string.slice(first, 0, 6)
  let replacement = case string.slice(first, 6, 1) {
    "A" -> "B"
    _ -> "A"
  }
  let tampered =
    prefix <> replacement <> string.slice(first, 7, string.length(first))
  assert bearer_token.open(key, target, id, tampered) == Error(Nil)
  assert bearer_token.seal(key, target, id, "bad\r\n") == Error(Nil)
}

pub fn maximum_token_seals_and_opens_test() {
  let assert Ok(key) = bearer_token.key_from_hex(test_key)
  let token = string.repeat("x", 4096)
  let assert Ok(sealed) =
    bearer_token.seal(key, "https://example.com", "id", token)
  assert string.byte_size(sealed) <= 5503
  assert bearer_token.open(key, "https://example.com", "id", sealed)
    == Ok(token)
}
