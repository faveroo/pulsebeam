# Self-host Pulsebeam

The default development setup (`compose.yaml`) and the self-hosted stack
(`compose.selfhost.yaml`) are separate. The self-hosted stack builds the
compiled BEAM application and starts PostgreSQL, a migration job, one monitor,
and the web service. PostgreSQL has no host port; the UI binds to loopback
by default. The web and monitor use different non-admin database roles.

## First start

1. Copy `.env.selfhost.example` to `.env.selfhost`. Set three different
   passwords (run `openssl rand -hex 24` for each). The two application
   passwords must be at least 32 hexadecimal characters because Compose
   interpolates them into connection URLs. Do not commit this file.
2. Run:

   ```sh
   docker compose --env-file .env.selfhost -f compose.selfhost.yaml up -d --build
   curl --fail http://127.0.0.1:8080/healthz
   ```

   Visit `http://127.0.0.1:8080/` on that machine. If you change
   `PULSEBEAM_PORT`, change the configured origin too. For SSH tunnel access,
   forward the port to your loopback and use the corresponding origin.
3. Registration is off by default. To create the first account in a trusted
   environment, temporarily set `PULSEBEAM_REGISTRATION_OPEN=true` in the
   env file, run the same Compose up command, and visit `/register`. Promote
   that account as the database operator, substituting its username:

   ```sh
   docker compose --env-file .env.selfhost -f compose.selfhost.yaml \
     exec postgres psql -U pulsebeam -d pulsebeam \
     -c "UPDATE users SET role='admin' WHERE username='your_admin_username';"
   ```

   Return registration to `false` unless open enrollment is intentional.
   New accounts never get admin permissions from the website.
4. Set `PULSEBEAM_MANAGED_HOSTS` to the exact HTTPS hostnames your operator
   permits people to monitor. Empty means the browser cannot add endpoints.
   Optionally set PULSEBEAM_POST_HOSTS to the exact subset approved for recurring POST; empty denies POST, including previously saved POST monitors after restart. See [custom HTTP monitors](http-monitors.md).
   Apply env changes with the same Compose command. Add private services in
   `/my`; a private-only install does not need an administrator account.

## Optional shared Status page

New installations are private by default. Opening `/` takes you to sign-in
or your private dashboard. With Status off, `/status`, legacy public catalog
and detail URLs, public JSON, and public administration return 404.

Set `PULSEBEAM_STATUS_ENABLED=true` in `.env.selfhost` and rerun Compose to
enable Status. An admin can then publish selected services through `/admin`.
Anyone who can reach your web instance can see their status and technical
history without an account. Private services never appear. Existing
`/services` and `/services/<id>` links and JSON paths still work; new links
use `/status`. Keep the instance behind your network or VPN if the page is
for internal use only. This is your own installation's page, not a listing
on the official Pulsebeam site. No services or telemetry are sent there.
Public status does not imply public registration: the registration setting
is independent, and no account is required just to view Status.

To run the public Status + invite-only signup profile, follow the separate
[hosted deployment guide](hosted.md).

Comments, failure reports and moderation are off by default. To show them,
also set `PULSEBEAM_STATUS_SOCIAL_ENABLED=true`. Following published services
and receiving in-app incident alerts does not require comments or reports.
Turning either setting off hides its features without deleting stored data.

## Network and data boundaries

- For internet-facing use, put the app behind an HTTPS reverse proxy, set
  `PULSEBEAM_WEB_ORIGIN` to its exact browser origin, and keep the app port
  loopback-only. Rate-limit every request (especially login and registration) at that
  proxy and impose header, body and connection limits. Do not expose a
  direct bypass. Sample directives are in `docker/nginx.conf.example`.
- The monitor verifies TLS and does not follow redirects. Allow only operator
  trusted domains and enforce outbound firewall rules to limit where the monitor
  can connect. Managed transport address validation and pinning do not replace
  independent network enforcement.
- Alerts are delivered to the signed-in user's **in-app inbox**, not by mail,
  Slack, SMS, or a third-party service. Comments and failure reports do not
  modify technical status or Health Score. Admins hide content without
  deleting authored evidence. Removing a public listing stops monitoring
  it and keeps its check history.
- Run one monitor per database. Back up the PostgreSQL volume; keep the
  database and application secrets private.

## Upgrade and testing

Back up PostgreSQL before upgrading. Keep a production datastore separate
from development/test. The migrator records applied files and can adopt the
original two migration schema (v0.1 through v0.5); it keeps original service
IDs and check history. Existing ownerless private services remain operator
only. Already instrumented installations with a migration ledger can rerun
the migration job without reapplying DDL. If you applied 0003–0005 manually
before using this stack, audit and baseline those migrations before pointing
the migrator at that database; it will not silently infer them.

On upgrade, keep your existing env file. If `PULSEBEAM_STATUS_ENABLED` is
unset, the migration preserves Status only for databases with at least one
already-published service at migration time (paused listings count).
An explicit `false` overrides this behavior and always keeps Status off.
An explicit `true` enables Status even with no published services yet.

The CI exercises public and private HTTP boundaries with PostgreSQL and
runs the self-host stack against a fresh short-lived volume, including a
real monitor probe against the application's own health check.

For private HTTPS monitors requiring authentication, configure the optional encryption key as described in [Bearer tokens](bearer-tokens.md).

See [deployment security](deployment-security.md) for proxy limits, host
egress policy, application resource ceilings and supply-chain verification.
