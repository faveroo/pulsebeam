\getenv web_password PULSEBEAM_WEB_PASSWORD
\getenv monitor_password PULSEBEAM_MONITOR_PASSWORD

BEGIN;
SELECT 'CREATE ROLE pulsebeam_web LOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION'
WHERE NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'pulsebeam_web')
\gexec
SELECT 'CREATE ROLE pulsebeam_monitor LOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION'
WHERE NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'pulsebeam_monitor')
\gexec
ALTER ROLE pulsebeam_web PASSWORD :'web_password';
ALTER ROLE pulsebeam_monitor PASSWORD :'monitor_password';
GRANT USAGE ON SCHEMA public TO pulsebeam_web, pulsebeam_monitor;

-- Provenance is not writable by the web role, even by direct SQL.
REVOKE INSERT, UPDATE ON services FROM pulsebeam_web;
GRANT SELECT ON services TO pulsebeam_web;
GRANT INSERT (id, owner_id, name, url, expected_status, interval_seconds, enabled, visibility,
  request_method, request_payload, request_content_type, expected_body, expected_body_mode,
  bearer_token_ciphertext) ON services TO pulsebeam_web;
GRANT UPDATE (name, url, expected_status, interval_seconds, enabled, visibility,
  request_method, request_payload, request_content_type, expected_body, expected_body_mode,
  bearer_token_ciphertext) ON services TO pulsebeam_web;
GRANT SELECT ON service_checks, incidents, status_upgrade_default TO pulsebeam_web;
GRANT SELECT ON users TO pulsebeam_web;
GRANT INSERT (username, password_hash) ON users TO pulsebeam_web;
GRANT SELECT ON registration_invites TO pulsebeam_web;
GRANT UPDATE (used_at) ON registration_invites TO pulsebeam_web;
-- Row locks used for moderation require UPDATE privilege on some user column.
GRANT UPDATE (created_at) ON users TO pulsebeam_web;
GRANT SELECT, INSERT, DELETE ON user_sessions, service_favorites TO pulsebeam_web;
GRANT SELECT, UPDATE ON incident_alerts TO pulsebeam_web;
GRANT SELECT, INSERT, UPDATE ON community_comments, community_failure_reports TO pulsebeam_web;

GRANT SELECT ON services, service_favorites TO pulsebeam_monitor;
GRANT SELECT, INSERT ON service_checks TO pulsebeam_monitor;
GRANT EXECUTE ON FUNCTION public.prune_old_service_checks(integer) TO pulsebeam_monitor;
GRANT SELECT, INSERT, UPDATE ON incident_check_state, incidents TO pulsebeam_monitor;
GRANT INSERT, SELECT ON incident_alerts TO pulsebeam_monitor;
GRANT USAGE, SELECT ON SEQUENCE service_checks_id_seq, incidents_id_seq, incident_alerts_id_seq TO pulsebeam_monitor;
COMMIT;
