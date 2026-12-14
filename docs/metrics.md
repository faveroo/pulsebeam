# Service metrics (v0.3)

The metrics command reads PostgreSQL history for one service for the last
24 hours, 7 days, or 30 days. Set `PULSEBEAM_METRICS_DATABASE_URL` in your
environment to a role with `SELECT` on `service_checks` and no permission
to modify it. This can be the same read-only role used by incident triage.
Only request services you are authorized to view; this version has no
per-user access control.

```sh
gleam run -m pulsebeam/metrics/cli -- SERVICO_UUID 24h
gleam run -m pulsebeam/metrics/cli -- SERVICO_UUID 7d 2026-12-14T18:00:00Z
```

The command accepts `24h`, `7d`, or `30d` and an optional RFC3339
reference time. Without it, it uses the current time. The window includes
both boundaries and excludes future observations.

- **Average latency** is the sum of measured HTTP response durations
  divided by the number of measured responses. It includes responses
  with an unexpected status (e.g. a measured 503). Transport failures
  and missing measurements are excluded. A measured `0 ms` is valid;
  zero valid readings produce `N/A`. The command prints the number of
  samples contributing to the average. A recent service can have a
  useful average even when a complete period has not elapsed.
- **Uptime** is observed `UP` checks divided by all checks in the same
  window, including transport failures. Consistent with the existing core,
  it requires at least one check at or before the start of the window
  and one in the window; otherwise it is `N/A`. This is check-based,
  not a time-weighted SLA or a guarantee of continuous coverage.

For example, two measured HTTP responses at 0 ms and 120 ms plus a
timeout give 2 latency samples and a mean of 60 ms, not 40 ms. If
only the first check was `UP` and there is coverage at the beginning
of the window, uptime is 1 out of 3 (about 33.3%).

The database calculates the counts and sum in one SELECT using the
service/time index. Raw history is not returned to the command line.
This milestone does not add an HTTP API or require a schema migration.
