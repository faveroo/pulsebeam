import gleam/string
import pulsebeam/json_fields

pub fn nested_required_fields_ignore_extra_and_key_order_test() {
  assert json_fields.match_fields(
      "{\"success\":true,\"data\":{\"id\":1,\"name\":\"John\"}}",
      "{ \"data\": {\"extra\":false, \"name\":\"John\", \"id\":1.0}, \"success\":true, \"extra\":0 }",
    )
    == json_fields.Matched
}

pub fn null_and_missing_are_distinct_test() {
  assert json_fields.match_fields("{\"x\":null}", "{\"x\":null,\"y\":1}")
    == json_fields.Matched
  assert json_fields.match_fields("{\"x\":null}", "{}") == json_fields.Mismatch
  assert json_fields.match_fields("{\"x\":{\"y\":null}}", "{\"x\":{}}")
    == json_fields.Mismatch
}

pub fn values_are_type_sensitive_and_root_must_be_object_test() {
  assert json_fields.match_fields("{\"n\":1}", "{\"n\":\"1\"}")
    == json_fields.Mismatch
  assert json_fields.match_fields("{\"n\":true}", "{\"n\":1}")
    == json_fields.Mismatch
  assert json_fields.match_fields("{\"n\":1}", "[1]") == json_fields.Mismatch
  assert json_fields.match_fields("{}", "42") == json_fields.Mismatch
  assert json_fields.match_fields("{}", "{}") == json_fields.Matched
}

pub fn arrays_use_exact_order_length_and_object_keys_test() {
  let expected = "{\"list\":[{\"x\":1},null,true]}"
  assert json_fields.match_fields(expected, "{\"list\":[{\"x\":1},null,true]}")
    == json_fields.Matched
  assert json_fields.match_fields(expected, "{\"list\":[null,{\"x\":1},true]}")
    == json_fields.Mismatch
  assert json_fields.match_fields(
      expected,
      "{\"list\":[{\"x\":1},null,true,2]}",
    )
    == json_fields.Mismatch
  assert json_fields.match_fields(
      expected,
      "{\"list\":[{\"x\":1,\"y\":0},null,true]}",
    )
    == json_fields.Mismatch
}

pub fn numbers_are_compared_without_rounding_or_type_coercion_test() {
  assert json_fields.match_fields("{\"x\":1}", "{\"x\":1.000e+0}")
    == json_fields.Matched
  assert json_fields.match_fields("{\"x\":0}", "{\"x\":-0.0e99999}")
    == json_fields.Matched
  assert json_fields.match_fields("{\"x\":1e1000000}", "{\"x\":10E999999}")
    == json_fields.Matched
  assert json_fields.match_fields("{\"x\":1e1000000}", "{\"x\":1e1000001}")
    == json_fields.Mismatch
  assert json_fields.match_fields(
      "{\"x\":0.123456789012345678901}",
      "{\"x\":0.123456789012345678902}",
    )
    == json_fields.Mismatch
  assert json_fields.match_fields(
      "{\"x\":9007199254740993}",
      "{\"x\":9007199254740992.0}",
    )
    == json_fields.Mismatch
  assert json_fields.match_fields("{\"x\":-12300.0}", "{\"x\":-1.23e4}")
    == json_fields.Matched
}

pub fn malformed_duplicate_and_trailing_json_rejected_test() {
  assert !json_fields.valid_expectation("[]")
  assert !json_fields.valid_expectation("null")
  assert !json_fields.valid_expectation("")
  assert !json_fields.valid_expectation("{\"a\":1, \"a\":2}")
  assert !json_fields.valid_expectation("{\"a\":{\"x\":1,\"x\":2}}")
  assert !json_fields.valid_expectation("{\"a\":1} garbage")
  assert !json_fields.valid_expectation("{\"a\":1}\u{00a0}")
  assert json_fields.valid_expectation("{\"a\":1}\r\n")
  assert json_fields.match_fields("{}", "{") == json_fields.InvalidJson
  assert json_fields.match_fields("{}", "{\"a\":1,\"a\":2}")
    == json_fields.InvalidJson
  assert json_fields.match_fields("{}", "{}{}") == json_fields.InvalidJson
  assert json_fields.match_fields("{}", "\"not an object\"")
    == json_fields.Mismatch
}

pub fn depth_and_byte_caps_are_conservative_test() {
  let deep =
    "{\"x\":" <> string.repeat("[", 65) <> "0" <> string.repeat("]", 65) <> "}"
  assert !json_fields.valid_expectation(deep)
  assert json_fields.match_fields("{}", deep) == json_fields.Unavailable
  let huge = "{\"x\":\"" <> string.repeat("a", 65_536) <> "\"}"
  assert json_fields.match_fields("{}", huge) == json_fields.Unavailable
  let quoted = "{\"x\":\"" <> string.repeat("[", 65) <> "\"}"
  assert json_fields.valid_expectation(quoted)
  assert json_fields.match_fields("{}", quoted) == json_fields.Matched
}
