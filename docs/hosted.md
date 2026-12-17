# Official Pulsebeam deployment

This profile uses the same app and database schema as
[self-hosting](self-hosting.md). It opens on the public **Status** catalog;
**My Pulsebeam** still requires an account, and only the database operator
can issue signup codes. Comments and failure reports stay off. An account
created by invitation is a member, never an admin. Only explicit admin
publishing adds a service to the catalog; member monitors remain private.

## Prepare and start

1. Copy `.env.selfhost.example` to `.env.hosted` and generate three distinct
   passwords as described in the self-host guide. Set
   `PULSEBEAM_HOSTED_ORIGIN=https://pulsebeam.example.com` to your exact HTTPS
   origin without a trailing slash. Use a separate stack and volume from
   development and existing self-hosted instances; choose another
   `PULSEBEAM_PORT` if the same machine already uses port 8080.
2. Configure an HTTPS reverse proxy to forward to the loopback app port.
   Keep PostgreSQL and the app port off the public network. Apply per-client and aggregate
   limits to all routes, with tighter POST limits at the ingress
   (see [example](../docker/nginx.conf.example)). If behind another proxy,
   configure trusted client IP handling before using per-IP limits.
3. Start the stack and check it through the configured HTTPS origin:

   ```sh
   docker compose --env-file .env.hosted -f compose.selfhost.yaml -f compose.hosted.yaml up -d --build
   curl --fail https://pulsebeam.example.com/healthz
   ```

The hosted overlay enables Status and enforces invite-only enrollment even
if the shared env file had open registration enabled. Do not drop the overlay
from later Compose commands: by default the two profiles use different
project names and databases.

## Issue and use an invitation

As the database operator, choose a lowercase username using 3–32 letters,
digits or underscores, and run:

```sh
docker compose --env-file .env.hosted -f compose.selfhost.yaml -f compose.hosted.yaml \
  exec -T postgres psql -U pulsebeam -d pulsebeam -XAtq -v ON_ERROR_STOP=1 \
  -v username=your_chosen_username -f - < scripts/issue_invite.sql
```

Share the username, the `/register` address and the code privately. The
recipient enters the code and chooses a password. The code expires in 48
hours, can be used once and is not put in the URL. Reissuing an unredeemed
invitation invalidates the previous code; keep it out of logs and tickets.
For the first administrator, invite that account, let its owner register,
then promote it via PostgreSQL as shown in the
[self-host guide](self-hosting.md#first-start), using the hosted Compose files.
The admin can then open `/admin` to publish the official services.

## Restrict monitoring before letting people in

The default empty `PULSEBEAM_MANAGED_HOSTS` prevents users from adding
endpoints in the browser. Configure only exact operator-approved HTTPS
hostnames. Accounts retain the existing per-user limit of 25 private
monitors and a minimum 30-second interval. Apply outbound firewall controls
for the monitor (deny infrastructure and other unintended destinations);
the managed transport validates and pins the resolved IP, but independent
network egress enforcement remains mandatory.
Recurring POST additionally requires the exact hostname in PULSEBEAM_POST_HOSTS, which defaults to empty. Allow only dedicated test endpoints and apply the Compose changes to restart both services. See [custom HTTP monitors](http-monitors.md).
Do not use this setup as an open service for monitoring arbitrary URLs.

If enabling private authenticated monitors, use a dedicated encryption key for both processes; see [Bearer tokens](bearer-tokens.md).

See [deployment security](deployment-security.md) for proxy limits, host
egress policy, application resource ceilings and supply-chain verification.
