-- Older ownerless rows are ambiguous: an administrator may have published
-- or archived them through the web UI. Treat every legacy row as managed.
ALTER TABLE services ADD COLUMN managed BOOLEAN NOT NULL DEFAULT TRUE;
ALTER TABLE services ADD CONSTRAINT services_owner_managed CHECK (owner_id IS NULL OR managed);

ALTER TABLE service_checks DROP CONSTRAINT service_checks_error_reason_check;
ALTER TABLE service_checks DROP CONSTRAINT service_checks_outcome_check;
ALTER TABLE service_checks ADD CONSTRAINT service_checks_error_reason_check CHECK (
  error_reason IN (
    'timeout', 'connection_failed', 'invalid_request', 'invalid_response',
    'content_mismatch', 'invalid_json', 'json_mismatch', 'body_unavailable', 'credential_unavailable', 'destination_denied'
  )
);
ALTER TABLE service_checks ADD CONSTRAINT service_checks_outcome_check CHECK (
  (http_status IS NOT NULL AND (
    error_reason IS NULL OR error_reason IN ('content_mismatch', 'invalid_json', 'json_mismatch', 'body_unavailable')
  ))
  OR (http_status IS NULL AND error_reason IS NOT NULL AND error_reason IN (
    'timeout', 'connection_failed', 'invalid_request', 'invalid_response', 'credential_unavailable', 'destination_denied'
  ))
);
