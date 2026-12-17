ALTER TABLE services
  ADD COLUMN bearer_token_ciphertext TEXT,
  ADD CONSTRAINT services_private_bearer_token CHECK (
    bearer_token_ciphertext IS NULL OR (
      visibility = 'private'
      AND octet_length(bearer_token_ciphertext) BETWEEN 4 AND 5503
      AND bearer_token_ciphertext LIKE 'v1:%'
    )
  );

ALTER TABLE service_checks DROP CONSTRAINT service_checks_error_reason_check;
ALTER TABLE service_checks DROP CONSTRAINT service_checks_outcome_check;
ALTER TABLE service_checks ADD CONSTRAINT service_checks_error_reason_check CHECK (
  error_reason IN (
    'timeout', 'connection_failed', 'invalid_request', 'invalid_response',
    'content_mismatch', 'invalid_json', 'json_mismatch', 'body_unavailable', 'credential_unavailable'
  )
);
ALTER TABLE service_checks ADD CONSTRAINT service_checks_outcome_check CHECK (
  (http_status IS NOT NULL AND (
    error_reason IS NULL OR error_reason IN ('content_mismatch', 'invalid_json', 'json_mismatch', 'body_unavailable')
  ))
  OR (http_status IS NULL AND error_reason IS NOT NULL AND error_reason IN (
    'timeout', 'connection_failed', 'invalid_request', 'invalid_response', 'credential_unavailable'
  ))
);
