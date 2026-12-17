# Deployment security and operational limits

For a public instance, use a dedicated host/network with the application's
loopback port reachable only by the trusted TLS ingress. Postgres has no host
port. Do not publish the database or monitor ports. The Compose stack does not
install or manage the host firewall or the TLS ingress.

## Ingress

Use [nginx.conf.example](../docker/nginx.conf.example) inside the nginx HTTP
context; substitute your exact DNS name, certificate/key paths and loopback
port, and review and test with `nginx -t` before reload. Use only trusted
certificates; the checked-in certificate paths are placeholders. Set the
application origin to the exact HTTPS origin. HSTS is added to HTTPS responses
(including failures); use a separate HTTP-to-HTTPS redirect at ingress if a
plaintext listener is needed. Never enable a plaintext app bypass.

The example limits per-client and aggregate request rates and connections on all
routes, with a stricter POST budget. It bounds request headers/body and
connection/read/write idle time. The 64 KiB body budget matches the application's
encoded form limit, not the decoded payload limit. Tune budgets against realistic
traffic after measuring and do not disable guardrails to accommodate overload.
If another proxy precedes nginx, configure correct real-IP extraction using
explicitly trusted proxy addresses, and block direct access from other sources.
Never trust arbitrary forwarded IP headers.

## Egress (defense in depth)

Managed requests use the exact approved HTTPS hostname list, address policy and
pinned resolved destination with original TLS identity. Optional
`PULSEBEAM_MANAGED_PRIVATE_CIDRS` entries explicitly permit only approved
RFC1918/ULA ranges for intranet monitoring; keep empty unless intentional intranet destinations are required.
Changing policy requires restarting the monitor. An explicitly trusted
operator-managed SQL row with `managed=false` is outside the web-managed
provenance policy; only the database operator may set that field. All old
rows are treated as managed on migration unless reviewed and explicitly marked
trusted by the operator. Do not blanket-mark existing services trusted.

Application policy does not replace network enforcement. Before any untrusted
account is admitted, use a dedicated outbound firewall/gateway allowing only
reviewed destination IP/CIDR and HTTPS port, with restricted DNS resolution.
Prevent access to metadata, link-local addresses, infrastructure/control
planes and other host services. Only open intentional intranet destinations
in both the app and firewall policies. A trusted legacy HTTP operator monitor
needs a separately reviewed network rule; never open arbitrary HTTP by default.

For Linux Docker bridge deployments, [monitor-egress.nft.example](../docker/monitor-egress.nft.example)
is a starting nftables policy, not an automatically applied firewall. Determine
the actual outbound and database bridge interface names by inspecting the stack
networks and their host interfaces; do not rely on example placeholders.
Populate `approved_v4`/`approved_v6` with vetted exact addresses or narrow
ranges, never unrestricted ranges; DNS changes require deliberate updates.
The policy denies outbound forwarding except explicitly listed TCP/443
destinations, and denies direct access to host services on both bridges. Docker
embedded DNS is local to containers and may forward independently: constrain
the host's configured upstream resolver as well. Ensure Docker's own forwarding
and firewall rules remain effective, verify both IPv4 and IPv6, and isolate
other co-located workloads. For other platforms implement equivalent controls
at the network boundary. Install/reload firewall rules only with operator
approval, after `nft -c -f <reviewed-file>` in a staging environment, before
monitor startup. Check effective policy and synthetic allowed/denied
destinations and confirm the database and local HTTPS ingress still function;
never test with actual customer data.

## Container and data budgets

The application release processes run as nonroot, with all Linux capabilities
dropped, no-new-privileges, read-only root filesystems and bounded temporary
storage. Both web and monitor default to 512 MiB memory (no additional swap) and 256 PID ceilings,
configurable in the private env file. These are conservative starter budgets,
not a production capacity claim; BEAM scheduler defaults are bounded to fit these PID limits even on large hosts. CI checks the actual configured ceilings and
logs observed smoke-test memory use. Size under representative synthetic load,
considering TLS, CPU, host memory, database connections and disk budget. Review
restart and OOM logs rather than removing limits silently.

Run one monitor per database; there is no leader election, durable queue for
interrupted checks, or application-wide graceful shutdown. Keep databases on
private networks and protect
credentials/backups. Monitor volume usage. History retention is disabled by
default; `PULSEBEAM_HISTORY_RETENTION_DAYS` optionally sets an explicit
minimum of 220 days. Review backup and retention obligations before enabling
deletion.

## Dependency and runtime review

CI checks exact locked Hex versions via the OSV querybatch API. An unavailable
or incomplete audit fails the check; an advisory requires evaluation before
merge. This is not an audit of every library, OTP, the base OS or image layer.
The Rebar3 CI and Docker build pin is 3.28.1, the version recommended by
[Hex's registry-signing follow-up](https://hex.pm/blog/security-incident-follow-up).
Gleam's registry signing transition must be monitored separately; the pinned
Gleam release is unchanged until a compatible verified update is available.

For production builds, record deployed image digests and scan the exact
built image and PostgreSQL/base images using an approved, up-to-date scanner
(e.g. Docker Scout or Trivy). Confirm OS/OTP packages, review advisories,
and rebuild/test before deliberate image upgrades. Base images and CI fixture images are pinned to verified official registry
manifest-list digests (2026-12-17). Review those pins regularly: fetch updated
official manifest digests, compare platform support and vulnerability findings,
rebuild in CI and promote a tested image deliberately. Pins improve
reproducibility, not immunity to vulnerabilities; registry scanning, immutable
release promotion and actual host/firewall controls remain operator
responsibilities, not guarantees conferred by green CI.
