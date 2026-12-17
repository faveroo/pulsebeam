# Custom HTTP monitors

Private monitors support GET, HEAD and POST. Existing monitors remain GET with status-only validation after migration.
Configure the target URL, interval, expected HTTP status and an optional response assertion. A check is UP only if the expected status and the configured assertion both pass. HEAD checks the status only.

### Response validation

- **Trecho literal (contains):** a case-sensitive UTF-8 substring. An empty value disables body validation. This is the unchanged default for monitors created before JSON validation.
- **Campos JSON (json_fields):** provide a JSON object with required fields and their expected typed values, for example:

  ```json
  {"status":"ok","database":{"connected":true}}
  ```

  A response such as `{"database":{"connected":true,"latency_ms":12},"status":"ok","timestamp":"2026-12-17T18:00:00Z"}` passes. Object property order and formatting are irrelevant. Required objects are matched recursively (extra fields are ignored), but arrays must match fully, in order, including their elements. A missing field differs from explicit `null`, and `"true"` differs from `true`. Only a JSON object is accepted as the expectation; malformed expectations cannot be saved. Duplicate object keys are rejected to avoid ambiguous results. Numeric values are compared exactly (e.g. `1`, `1.0`, and `1e0` are equal, but `"1"` is not).

| Result (when status is as expected) | Check |
| --- | --- |
| Valid JSON with all required values | UP |
| Response is not valid JSON | DOWN — invalid JSON |
| JSON is valid but fields or values differ | DOWN — JSON mismatch |
| Body cannot be validated (too large, not UTF-8, or over 64 nested objects/arrays) | DOWN — body unavailable |

The actual HTTP status and elapsed latency remain visible. If the HTTP status itself differs, that reason takes precedence.

POST is disabled by default in both deployment profiles. Set PULSEBEAM_POST_HOSTS to a comma-separated subset of PULSEBEAM_MANAGED_HOSTS that explicitly allows recurring POST; apply the Compose configuration to restart both web and monitor. Removing the host prevents future sends after the monitor restarts, even for an existing POST configuration.

POST supports an optional request payload (8 KiB) and a fixed selection of Content-Type values. The user must confirm every save of POST configuration. POST is repeated at the configured interval, so only use a deliberately safe, test-oriented endpoint; do not point it at payments, email sending, destructive operations or a resource creation endpoint that changes production state. Use synthetic payloads and expectations, not tokens, credentials, personal or sensitive data. The configuration is stored in the database and displayed to its owner, not encrypted separately.

All checks use an HTTP/1.1 streaming client (Gun 2.9.0), with one receive credit at a time and a **64 KiB response-body budget** even for non-2xx or status-only checks. A declared body length above the limit cancels after headers; otherwise the transfer is closed as soon as the next chunk would exceed the budget. The check never accumulates or validates an oversized body. An oversized, interrupted or timed-out body is reported unavailable with the actual HTTP status and elapsed latency when those headers were received; if the HTTP status is already unexpected, that reason takes precedence. HEAD and other bodyless responses need no body transfer. Non-UTF-8 bodies fail only when a content assertion is configured; expectation length stays at 1 KiB.

The client also has 16 KiB header-block / 8 KiB trailer-block parser buffer limits (plus validation of decoded header sizes), 64 headers and four informational responses per HTTP/1.1 stream. Connection/TLS phases are individually limited to four seconds, idle response waits to three seconds, and each request to twelve seconds total; no redirects or automatic retries. Socket/TLS buffering, protocol framing and the final delivered chunk can account for some additional wire bytes before cancellation, so this is not a guarantee of exactly 64 KiB of raw network traffic or whole-process memory. Keep approved endpoints small and use network egress limits in addition to application budgets. No body or request credentials are stored in history or returned on public pages.

The existing managed HTTPS host allowlist remains mandatory for all private web-created monitors. TLS verification stays enabled and redirects are disabled; arbitrary headers, URL queries and userinfo are intentionally unsupported. Private monitors can optionally authenticate with an encrypted [Bearer Token](bearer-tokens.md). Use network-level egress restrictions as well. Public Status publication through the administrator remains status-only GET, and the custom payload/expectation is never exposed on public routes.

## Recovering from validation errors

The private monitor create and edit forms retain bounded, safe input when a configuration is rejected. Unauthorized URLs and unsafe or oversized text are cleared. Bearer tokens are never returned; supply them again when needed. POST and token removal must be explicitly reconfirmed. An invalid edit keeps the persisted settings in use, including the existing credential, until a valid submission succeeds. If the database cannot confirm a write, check the saved service before retrying.

![A private monitor edit displaying the validation error and retained draft](screenshots/monitor-validation.png)
