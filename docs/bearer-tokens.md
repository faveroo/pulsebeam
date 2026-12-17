# Bearer tokens for private monitors

Use a dedicated least-privilege token scoped to a safe, operator-approved HTTPS
endpoint. This feature supports the standard `Authorization: Bearer <token>`
header for private monitors; arbitrary headers, URL credentials, Basic Auth,
and public Status authentication are not supported.

## Operator setup

Generate a dedicated 256-bit encryption key on your deployment host:

```sh
openssl rand -hex 32
```

Save its output privately as `PULSEBEAM_TOKEN_KEY` in the deployment's secret
environment (or untracked `.env.selfhost`). Both the web and the monitor must
receive the **same** key. Keep it out of Git, logs, backups of the database
and shared screenshots; back up the key separately in a restricted secret
manager. Compose's self-hosted profile passes the variable to both containers
and the hosted overlay inherits it. Apply the deployment configuration to
recreate web and monitor. An empty, malformed or absent key disables creation
and replacement of bearer tokens, while existing authenticated monitors fail
closed rather than emitting a request without authentication.

The bearer credential is validated as a 1–4096-byte RFC 6750 token. Only
private services with the exact operator-managed HTTPS hostname may send it
(port 443, TLS verification on, no redirects; the allowlist is checked again
at send time). Recurring POST still additionally requires POST-host approval
and confirmation. Removing a hostname from `PULSEBEAM_MANAGED_HOSTS` and
restarting the processes prevents further authenticated requests to that host.

## Editing and rotation

The owner supplies the token once; only its presence is displayed later. An
empty field keeps the existing credential on the exact same URL. To change
the URL of an authenticated monitor, remove its token explicitly or provide a
replacement appropriate for the new target. Removing a token does not require
the old encryption key. Replace a token whenever it expires or is revoked;
do not paste it into a payload or expected response.

Tokens are encrypted at rest with AES-256-GCM, fresh random 96-bit nonce and
128-bit authentication tag. Ciphertext authentication binds the exact persisted
URL and service ID. Plaintext tokens do not enter SQL parameters or historical
results; only the monitor decrypts a token to build an authorized request.
Database backups contain ciphertext, not the key. Protect the running web/
monitor processes and their environment; encryption at rest does not protect
against a compromised application host.

To rotate the operator encryption key, first pause affected services and
remove their saved bearer credentials, then replace the key in the shared
environment and restart both containers. Owners re-enter tokens under the new
key and can resume monitoring. This implementation does not automatically
reencrypt existing ciphertext; changing or losing the key without removing
credentials leaves affected monitors down with a credential-unavailable
diagnostic until their tokens are explicitly replaced or removed.
