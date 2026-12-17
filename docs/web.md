# Pulsebeam public web and API

The web process serves a server-rendered Status catalog, per-service metrics for 24 hours, 7 days, or 30 days, and an accessible table of up to 100 recent checks per service. Catalog pages contain up to 30 services and have previous/next navigation. All detail data are read together in a repeatable-read, read-only PostgreSQL transaction. A disabled public service shows Paused; an enabled service with no observation shows No data. Observations older than two configured intervals plus 60 seconds are Stale, not Up or Down. The API preserves its existing status enum: stale observations have `status: "unknown"`, `freshness: "stale"` and `last_observed_status` describing the historical result. Freshness is one of `fresh`, `stale`, `no_data` or `paused`; the new fields do not change historical observations, metrics or pagination. The UI shows the most recent observation and when it was checked, not a live probe.

## Run

Apply the normal Pulsebeam migrations. Give a dedicated web role access to the public projection fields and history (provision its login and credentials outside version control):

```sql
GRANT SELECT (id, name, enabled, visibility, interval_seconds) ON services TO pulsebeam_web;
GRANT SELECT (id, service_id, checked_at, status, http_status, latency_ms)
ON service_checks TO pulsebeam_web;
```

Existing standalone read-only roles need the additional `interval_seconds` column grant when upgrading; the Compose web role already has service SELECT access. The interval is used internally, not exposed in the public API.

Set `PULSEBEAM_WEB_DATABASE_URL` in the environment to that role's database URL, then:

```sh
PULSEBEAM_STATUS_ENABLED=true gleam run -m pulsebeam/web
```

By default the web process listens on `127.0.0.1:8080`; override with `PULSEBEAM_WEB_BIND` and `PULSEBEAM_WEB_PORT` when needed. Run the existing monitor as a separate process. For external access, put the web process behind an HTTPS reverse proxy with request/time limits; do not expose PostgreSQL. The standalone command is read-only and does not register services, run monitoring probes, or make external requests.

| Interface | Example |
| --- | --- |
| Status catalog | `/status?page=2` |
| Service detail | `/status/<uuid>?period=7d` |
| JSON catalog | `/api/v1/services?page=2` |
| JSON service, metrics and bounded observations | `/api/v1/services/<uuid>?period=30d` |
| Database readiness | `/healthz` |

The legacy `/services` and `/services/<uuid>` paths are aliases. For the full platform, see [self-hosted Status settings](self-hosting.md#optional-shared-status-page).

Only `community` rows are visible in the catalog and details. Private and missing IDs return the same status and body. Neither known public nor private target URLs are exposed. The monthly Health Score is computed after the service passes the same public visibility filter.

## Smoke test

In a migrated, disposable `pulsebeam_test` database, set `PULSEBEAM_DATABASE_URL` to a fixture-writer account and `PULSEBEAM_WEB_DATABASE_URL` to the separate restricted role above. With Python 3 and `psql` installed, run:

```sh
python3 scripts/test_public_web.py
```

The test creates local fixtures, starts Mist on a free loopback port, exercises real HTML/JSON routes and verifies private/missing equivalence, escaping, metrics and URL non-disclosure. It removes its own fixture rows afterward.
