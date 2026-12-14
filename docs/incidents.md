# Incidents, favorites and inbox alerts

The monitoring process still only appends service checks. Migration 0004
derives incidents and inbox alerts in the same PostgreSQL transaction. A
first recorded DOWN starts an incident, consecutive DOWN checks leave it
open, and a subsequent UP closes it. A single DOWN counts; there is no
confirmation delay or external notification provider. Stored times are
observation times, not proven moments of failure or recovery.

Events use `(checked_at, check_id)` ordering. A per-service state row
serializes concurrent writers; a late check remains queryable in its raw
history but never rewrites the active incident or generates alerts. If
two same-timestamp observations conflict, the higher check ID wins once
processed; an older check that arrives after the watermark is ignored by
incident tracking. Existing open outages are reconstructed during
migration, but pre-migration closed outages and notifications are not
backfilled. Apply the migration before resuming the monitor on an existing
installation; it must lock the checks table while initializing state.

A favorite can only target a currently public Community service. Current
followers get one in-app alert when an incident opens and one when it
recovers. An alert that was legitimately received remains in the inbox
after unfavoriting while the service stays public; unfavoriting stops
future alerts. Existing public alerts and favorites stop being visible if a
service is made private. Admins should not republish a private service ID
to share its previously private history; register a fresh public service
instead.

The repository exposes public incident history, plus favorite and inbox
operations scoped to the user ID supplied by an authenticated route. Never
trust a user ID from request fields. The latest 50 incidents and inbox
entries are returned newest first. Marking a read alert twice preserves
its original read time.

Because incident recording is atomic with check persistence, an
independently configured monitor database role needs privileges for the
state, incident, favorite and alert tables accessed by the trigger, not
just INSERT on `service_checks`. The standard local installer uses the
database owner.
