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

   Visit `http://127.0.0.1:8080/` on that machine. Do not expose the app
   directly to other machines or untrusted users; review the network safeguards
   below. If you change `PULSEBEAM_PORT`, change the configured origin too. For SSH tunnel access,
   forward the port to your loopback and use the corresponding origin.
3. Registration is off by default. To create the first account in a trusted
   environment, temporarily set `PULSEBEAM_REGISTRATION_OPEN=true` in the
   env file, run the same Compose up command, and visit `/register`. Promote
   that account only if shared Status administration is required. As the database
   operator, substitute its exact username:

   ```sh
   docker compose --env-file .env.selfhost -f compose.selfhost.yaml \
     exec -T postgres psql -U pulsebeam -d pulsebeam -XAtq -v ON_ERROR_STOP=1 \
     -v username=your_admin_username -f - < scripts/promote_admin.sql
   ```

   Return registration to `false` and reapply Compose unless open enrollment
   is intentional.
   New accounts never get admin permissions from the website.
4. Set `PULSEBEAM_MANAGED_HOSTS` to the exact HTTPS hostnames your operator
   permits people to monitor. Empty means the browser cannot add endpoints.
   Optionally set `PULSEBEAM_POST_HOSTS` to the exact subset approved for
   recurring POST; empty denies POST, including previously saved POST monitors
   after restart. See [custom HTTP monitors](http-monitors.md).
   Apply env changes with the same Compose command. Add private services in
   `/my`; a private-only install does not need an administrator account.
   Use [managed egress](managed-egress.md) to explicitly permit intranet CIDRs
   and apply the independent firewall controls in [deployment security](deployment-security.md).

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
for internal use only. This is your own installation's page. There is no
centralized catalog or hosted Pulsebeam service.
Public status does not imply public registration: the registration setting
is independent, and no account is required just to view Status.

Comments, failure reports and moderation are off by default. To show them,
also set `PULSEBEAM_STATUS_SOCIAL_ENABLED=true`. Following published services
and receiving in-app incident alerts does not require comments or reports.
Turning either setting off hides its features without deleting stored data.

## Optional invitation-only enrollment

For controlled enrollment over HTTPS, set `PULSEBEAM_INVITE_ONLY=true` and
`PULSEBEAM_REGISTRATION_OPEN=false` in the same environment file. Configure
`PULSEBEAM_WEB_ORIGIN` to the exact HTTPS origin (without a trailing slash)
and reapply Compose. Invitation-only mode takes precedence over open enrollment
and requires HTTPS. It works independently of the Status setting.

Choose a lowercase username using 3–32 letters, digits or underscores. The
database operator can issue an invitation:

```sh
docker compose --env-file .env.selfhost -f compose.selfhost.yaml \
  exec -T postgres psql -U pulsebeam -d pulsebeam -XAtq -v ON_ERROR_STOP=1 \
  -v username=your_chosen_username -f - < scripts/issue_invite.sql
```

Share the username, the `/register` address and the code privately. The code
expires in 48 hours, is single-use and is not put in the URL. Reissuing an
unredeemed invitation invalidates the previous code. Keep invitation codes out
of logs and tickets. Invite-created accounts are members; promote an existing,
vetted account only when Status administration is required, using the script
from [first start](#first-start).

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

## Backups and upgrades

Before upgrading, stop the application writers (web and monitor), preserve the
exact environment configuration and image/source revision, and back up PostgreSQL.
For a standard self-host installation, create a logical backup with:

```sh
umask 077
docker compose --env-file .env.selfhost -f compose.selfhost.yaml stop web monitor
docker compose --env-file .env.selfhost -f compose.selfhost.yaml \
  exec -T postgres pg_dump -U pulsebeam -d pulsebeam -Fc > pulsebeam-backup.dump
```

Run these redirection examples in a POSIX shell (such as Linux or WSL), not
legacy Windows PowerShell, to preserve the binary dump. Store the backup,
env file and token-encryption key securely; keep the encryption key separate
from database backups. Verify the dump and rehearse restoration in an isolated
instance with the required database roles before a production upgrade.
The database dump is not a backup of cluster-wide roles or their passwords;
retain role provisioning information and secrets separately. Preserve the Compose project name and
data volume. Never run `docker compose down -v` during an upgrade.

After a verified backup, update the checkout to the intended revision and run
the same Compose up command from first start. Confirm migration success,
`/healthz`, owner-only access, intended Status settings and fresh observations.
If rollback requires a prior schema, restore coordinated database and application
versions rather than attempting to reverse SQL migrations automatically.

Keep a production datastore separate from development/test. The migrator records applied files and can adopt the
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

### Upgrading a legacy hosted-overlay installation

The old hosted Compose overlay is removed. If you previously used that overlay,
the default project name was `pulsebeam-hosted`, not `pulsebeam-selfhost`.
Before switching, stop the old application and back up its existing database
and configuration using the old deployment commands. Preserve its volume;
starting under a new project name would normally create an empty database.

In the existing private environment file (for example, `.env.hosted`):

- Copy the old `PULSEBEAM_HOSTED_ORIGIN` value into `PULSEBEAM_WEB_ORIGIN`
  and **remove** the old variable. A nonempty legacy variable blocks startup.
- Set `PULSEBEAM_STATUS_ENABLED=true`, `PULSEBEAM_REGISTRATION_OPEN=false`,
  `PULSEBEAM_INVITE_ONLY=true`, and `PULSEBEAM_STATUS_SOCIAL_ENABLED=false`
  explicitly to retain the previous access policy.
- Keep the existing passwords, encryption key, port and approved destinations.

Use the prior project name and the single self-host Compose file:

```sh
docker compose -p pulsebeam-hosted --env-file .env.hosted -f compose.selfhost.yaml up -d --build
```

If your installation used a custom project name, substitute that name. Use
the same project and env selection in **all** subsequent operator commands
(including backups, promotion and invitations). Confirm the existing data,
users, monitoring history and invitation-only enrollment are preserved.
No database migration is required specifically for removing this overlay;
normal release migrations still apply.

The CI exercises public and private HTTP boundaries with PostgreSQL and
runs the self-host stack against a fresh short-lived volume, including a
real monitor probe against the application's own health check.

For private HTTPS monitors requiring authentication, configure the optional
encryption key as described in [Bearer tokens](bearer-tokens.md).

See [deployment security](deployment-security.md) for proxy limits, host
egress policy, application resource ceilings and supply-chain verification.
