ALTER TABLE services
  ADD COLUMN request_method TEXT NOT NULL DEFAULT 'GET' CHECK (request_method IN ('GET', 'HEAD', 'POST')),
  ADD COLUMN request_payload TEXT NOT NULL DEFAULT '' CHECK (octet_length(request_payload) <= 8192),
  ADD COLUMN request_content_type TEXT NOT NULL DEFAULT '',
  ADD COLUMN expected_body TEXT NOT NULL DEFAULT '' CHECK (octet_length(expected_body) <= 1024),
  ADD CONSTRAINT services_request_shape CHECK (
    (request_method = 'POST' OR (request_payload = '' AND request_content_type = ''))
    AND (request_method <> 'HEAD' OR expected_body = '')
    AND request_content_type IN ('', 'application/json', 'text/plain', 'application/xml', 'application/x-www-form-urlencoded')
  );
ALTER TABLE service_checks DROP CONSTRAINT service_checks_error_reason_check;
ALTER TABLE service_checks DROP CONSTRAINT service_checks_outcome_check;
ALTER TABLE service_checks ADD CONSTRAINT service_checks_error_reason_check CHECK (
  error_reason IN ('timeout', 'connection_failed', 'invalid_request', 'invalid_response', 'content_mismatch')
);
ALTER TABLE service_checks ADD CONSTRAINT service_checks_outcome_check CHECK (
  (http_status IS NOT NULL AND (error_reason IS NULL OR error_reason = 'content_mismatch'))
  OR (http_status IS NULL AND error_reason IS NOT NULL AND error_reason <> 'content_mismatch')
);
