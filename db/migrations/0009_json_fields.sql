ALTER TABLE services
  ADD COLUMN expected_body_mode TEXT NOT NULL DEFAULT 'contains'
    CHECK (expected_body_mode IN ('contains', 'json_fields')),
  ADD CONSTRAINT services_json_expectation_check CHECK (
    expected_body_mode = 'contains'
    OR (request_method <> 'HEAD' AND expected_body IS JSON OBJECT WITH UNIQUE KEYS)
  );

ALTER TABLE service_checks DROP CONSTRAINT service_checks_error_reason_check;
ALTER TABLE service_checks DROP CONSTRAINT service_checks_outcome_check;
ALTER TABLE service_checks ADD CONSTRAINT service_checks_error_reason_check CHECK (
  error_reason IN (
    'timeout', 'connection_failed', 'invalid_request', 'invalid_response',
    'content_mismatch', 'invalid_json', 'json_mismatch', 'body_unavailable'
  )
);
ALTER TABLE service_checks ADD CONSTRAINT service_checks_outcome_check CHECK (
  (http_status IS NOT NULL AND (
    error_reason IS NULL OR error_reason IN ('content_mismatch', 'invalid_json', 'json_mismatch', 'body_unavailable')
  ))
  OR (http_status IS NULL AND error_reason IS NOT NULL AND error_reason IN (
    'timeout', 'connection_failed', 'invalid_request', 'invalid_response'
  ))
);
