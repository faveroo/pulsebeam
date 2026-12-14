# Incident triage prototype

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
