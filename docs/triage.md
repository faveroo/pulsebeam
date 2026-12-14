# Incident triage

## Run the deterministic history rule

Set `PULSEBEAM_TRIAGE_DATABASE_URL` in the environment using a dedicated
PostgreSQL role with `SELECT` on `service_checks` and no write privileges.
Pass the ID of a monitored service and, optionally, the IDs of up to five
services to compare. Use `agora` or a timestamp with its time zone.

```sh
gleam run -m pulsebeam/triage/cli -- <focus_uuid> agora <peer_uuid> [more_peer_uuids]
```

For a past incident replace `agora` with a timestamp such as
`2026-12-14T18:00:00Z`. Select peers you are authorized to inspect, ideally
ones that could share a dependency with the focus. Unlisted services are
not examined. The CLI does not query URLs, send data to a model, change
service state or launch the monitor.

### Evidence and decisions

1. Read at most six minutes of stored checks before the selected time,
   including both window edges. Each query is limited to 513 rows: if
   the extra row is present, that service is reported as unavailable
   rather than classifying an incomplete history.
2. Treat the latest reading as current only if it is at most two minutes
   old. Use the check's stored UP/DOWN status, which already accounts for
   the endpoint's configured expected HTTP response or a transport error.
   If the focus is healthy after a recent failure, suggest confirming
   recovery; if the focus has no usable reading, suggest collecting evidence.
   Neither of these cases needs a peer read.
3. When the focus is down, walk backward through its consecutive failures
   and do the same for each failing peer. The failure began sometime
   **after the last UP and by the first DOWN**. A narrow window is at most
   90 seconds. Overlapping narrow windows point toward checking shared
   dependencies. Non-overlapping windows indicate distinct start times and
   are investigated separately; a shared dependency can still be the cause.
4. If the focus is down and the other usable observations are healthy,
   investigate the focus first. Stale, missing, inconsistent or
   unavailable readings remain visible as evidence gaps. The tool
   never claims an exact onset time or a proven root cause.

For example, if Checkout last passed at 14:00:00 and first failed at
14:01:00, its onset is somewhere in those 60 seconds. If Search has an
overlapping window, look for a shared dependency. If Catalog was already
failing at 13:57, while Checkout still passed at 14:00, do not group all
three as one new incident just because they now return 503.

The [synthetic evaluation](../eval/triage/README.md) is separate from the
runtime. Its ten fixtures also exercise the CLI on PostgreSQL in CI using a
SELECT-only role.

## Offline prototype

Run the offline demo with `gleam run -m pulsebeam/triage/demo`. No database,
API key, network access (after dependencies are installed), or real endpoint
is needed. It runs three synthetic cases: only one service failing, several
failing in the same window, and missing evidence.

The loop starts with an explicitly authorized service and at most five
authorized peers. It looks at the latest check per service in a fixed
120-second window ending at the incident time. The simulated model requests
the primary reading, then requests comparisons only when the primary
reading shows a failure. Repeated or out-of-order tool calls are rejected.
The host builds findings from actual tool results and retains evidence,
including which readings were missing or unavailable. It never reports a
root cause from timing alone.

The Postgres reader is a separate adapter. It uses one bounded SELECT per
requested service and should be given credentials from a read-only database
role if used outside the demo. The host is responsible for selecting and
authorizing the IDs. This prototype has no tools for writes, deployments,
shell commands, or restarting services.

The simulated model demonstrates the interface and the limits of the loop,
not that an LLM improves triage. This version does not contact a model
provider. A future evaluation should compare all model outputs against the
scripted baseline before enabling any real data access.
