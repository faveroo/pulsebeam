/// Validate a JSON object of required fields. Duplicate keys and malformed JSON
/// are rejected instead of silently choosing one of the conflicting values.
@external(erlang, "pulsebeam_json_fields_ffi", "valid_expectation")
pub fn valid_expectation(expected: String) -> Bool

pub type Match {
  Matched
  InvalidJson
  Mismatch
  Unavailable
}

/// A response is parsed only after the transport's UTF-8 and size checks.
/// Objects outside arrays match required keys recursively. Arrays require
/// exact structure/order. No values from the response are returned or logged.
@external(erlang, "pulsebeam_json_fields_ffi", "match_fields")
pub fn match_fields(expected: String, actual: String) -> Match
