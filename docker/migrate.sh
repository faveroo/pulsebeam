#!/bin/sh
# Run before the application. A session lock serializes concurrent migrators.
set -eu
validate_password() {
  case "$1" in ""|*[!0-9a-fA-F]*) return 1;; esac
  [ "${#1}" -ge 32 ]
}
if ! validate_password "${PULSEBEAM_WEB_PASSWORD:-}"   || ! validate_password "${PULSEBEAM_MONITOR_PASSWORD:-}"   || [ "$PULSEBEAM_WEB_PASSWORD" = "$PULSEBEAM_MONITOR_PASSWORD" ]; then
  printf 'Set two distinct application passwords of at least 32 hexadecimal characters.\n' >&2
  exit 1
fi
migration_dir=${PULSEBEAM_MIGRATIONS_DIR:-/migrations}
[ -f "$migration_dir/0001_create_services.sql" ] || {
  printf 'Migration directory is missing expected files.\n' >&2
  exit 1
}
script=$(mktemp)
trap 'rm -f "$script"' EXIT
{
  cat <<'SQL'
SELECT pg_advisory_lock(182094711, 17520);
CREATE TABLE IF NOT EXISTS pulsebeam_schema_migrations (
  name text PRIMARY KEY, applied_at timestamptz NOT NULL DEFAULT now()
);
-- Adopt the original v0.1-v0.4 schema only if both known tables exist.
SELECT to_regclass('public.services') IS NOT NULL
   AND to_regclass('public.service_checks') IS NOT NULL
   AND NOT EXISTS (SELECT 1 FROM pulsebeam_schema_migrations) AS legacy_schema
\gset
\if :legacy_schema
  INSERT INTO pulsebeam_schema_migrations (name)
  VALUES ('0001_create_services.sql'), ('0002_create_service_checks.sql');
\endif
SQL
  for migration in "$migration_dir"/*.sql; do
    name=$(basename "$migration")
    case "$name" in *[!a-z0-9_.]*) exit 1;; esac
    printf "SELECT EXISTS (SELECT 1 FROM pulsebeam_schema_migrations WHERE name = '%s') AS already_applied\n\\\\gset\n\\\\if :already_applied\n\\\\else\nBEGIN;\n" "$name"
    # The runner owns the outer transaction so the ledger row commits with DDL.
    sed '/^BEGIN;$/d; /^COMMIT;$/d' "$migration"
    printf "\nINSERT INTO pulsebeam_schema_migrations (name) VALUES ('%s');\nCOMMIT;\n\\\\endif\n" "$name"
  done
  cat "${PULSEBEAM_ROLES_SQL:-/setup/roles.sql}"
} >"$script"
psql -X -v ON_ERROR_STOP=1 -f "$script"
