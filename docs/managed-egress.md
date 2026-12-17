# Managed monitor egress and upgrade

Web-managed private and administrator-published Status monitors remain subject
to the exact HTTPS host policy at **every** dispatch, including GET and HEAD.
POST still requires its separate allowlist, and bearer credentials retain
their separate policy and URL-binding checks. Removing a hostname from
`PULSEBEAM_MANAGED_HOSTS` and restarting the monitor stops future dispatches
for that hostname. The check records a safe `destination_denied` reason, not
a response from the destination. In-flight requests may already have been sent.

Both IPv4 and IPv6 answers are considered before each managed request.
A mixed allowed/denied result is denied entirely. Destination addresses must
be globally routable by default. Loopback, link-local (including metadata),
multicast, unspecified, reserved and IPv4-mapped IPv6 addresses are blocked.
The resolver returns one validated literal to the transport; it connects to
that literal instead of resolving again, while sending the original Host and
validating TLS against the original DNS hostname. Redirects remain disabled.
DNS failure or invalid policy fails closed.

For intentional intranet monitoring, set
`PULSEBEAM_MANAGED_PRIVATE_CIDRS` on the **monitor** to an explicit
comma-separated list of canonical RFC1918/IPv6 ULA subnet CIDRs (e.g.
`10.23.0.0/16,fd12:3456::/32`). Keep this empty unless intentional intranet monitoring is required.
Only the configured subnets inside 10/8, 172.16/12, 192.168/16 and fc00::/7
are eligible; broader/noncanonical/invalid or link-local entries deny the
policy. The exact HTTPS hostname still must be approved. This does not
replace egress firewall rules, reliable DNS, proxy controls, and infrastructure
isolation; route all monitor traffic through operator-controlled networking.
Never allow application infrastructure or sensitive internal services through
the approved CIDRs; use narrowly scoped subnets.

## Existing installations

Migration 0011 marks **all** existing rows managed, because old ownerless
records may have been created by the administrator's web UI, including
archived Status records. No history or configuration is deleted. Review
existing endpoints and approved hostnames before starting the updated
monitor. Any row not meeting the managed policy fails closed.

Explicitly trusted, ownerless operator configurations can use HTTP, IP
literals or intentionally trusted destinations for GET/HEAD. New operator
repository inserts carry trusted provenance; direct SQL inserts default
to managed unless the operator explicitly sets `managed=false`. To restore
an existing trusted operator-created row, identify and verify its original
provenance, target and ID independently, then update that exact ID as the
database operator. Do not bulk reclassify rows, administrator-published
Status rows, or private owner records. For example, in a disposable
development database:

```sql
UPDATE services SET managed=false
WHERE id='b66c18a0-3d4f-4da8-9873-ad42348875d3' AND owner_id IS NULL;
```

The database prevents owner-scoped rows from becoming trusted; the web role
cannot insert or update provenance. Trusted operator records are a specific
security boundary and do not inherit protection from the managed policy
unless they use POST or credentials (whose own send-time guards remain).
The operator must restrict these configurations and the database credentials.
Rollback does not undo already sent requests; restore a consistent database
backup and previous binary together, and keep network restrictions active.
