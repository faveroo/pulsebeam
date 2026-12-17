# Accounts and private monitoring

Apply `db/migrations/0003_accounts.sql` with a migration account allowed to
install the standard PostgreSQL `pgcrypto` extension. Existing services keep
their previous IDs and visibility. Older ownerless private rows are accessible
only to system operators and the monitoring runtime, not through user routes.

New accounts are always members. An operator may make a specific vetted user an
administrator in PostgreSQL; there is no public promotion endpoint. Usernames
are normalized to lowercase ASCII and passwords are 12–72 UTF-8 bytes. Passwords
are stored as salted bcrypt hashes (cost 12). Keep query parameter logging
disabled for authentication, including on errors.

Sessions last 12 hours and live on the server. PostgreSQL stores a SHA-256
digest, not the bearer token. For HTTPS deployments set the session cookie with
`Secure`, `HttpOnly`, `SameSite=Lax`, `Path=/`, and no Domain attribute. The HTTP
handler must verify the configured same-origin policy before all unsafe
methods, and verify the session-bound CSRF token on authenticated writes.
Clear the cookie and revoke the session on logout. Run expired session cleanup
periodically (`accounts.prune_expired` or an equivalent maintenance job).

Registration is closed by default. Operators may temporarily enable local enrollment or opt into invitation-only HTTPS enrollment (which takes precedence over open registration). See [self-hosting](self-hosting.md#optional-invitation-only-enrollment). On Internet-facing deployments,
enforce per-source request limits on login and registration at a trusted
reverse proxy, and do not trust client-supplied forwarding headers. The account
repository alone does not implement throttling. The monitoring runtime and web
application must not be reachable directly around that trusted ingress.

Private services are selected and updated with both the authenticated owner ID
and the service ID as database predicates. Community and ownerless services are
not returned. A member can register up to 25 endpoints, with an interval from
30 seconds to 24 hours. Private URLs require an explicit operator-approved
exact DNS allowlist, HTTPS on port 443, and no user info, query or fragment. An
empty allowlist denies web endpoint creation. Do not allow domains with
untrusted tenant-controlled DNS; the monitor must verify TLS, not follow
redirects and be subject to independent network egress controls. URL validation
only establishes the allowed name, not the destination IP.
