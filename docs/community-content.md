# Community comments and reports

Anonymous visitors can read up to 50 recent visible comments and see the
number of unhidden reports received in the last 24 hours on a listed
Community service. A paused service remains in the catalog; an owner-only
or withdrawn service is inaccessible through these queries.

Signed-in members can submit plain-text comments (1–1,000 Unicode code
points) and mark a possible failure. Comments are limited to one per
account per UTC minute; reports are deduplicated by account, service, and
UTC hour. Bucket boundaries deliberately are not rolling intervals.
Both limits are enforced by PostgreSQL under concurrent writes. A
moderated item still consumes its original rate bucket.

The moderation queue shows up to 100 recent, unhidden entries. Hiding a
comment or report requires the database's current `admin` role;
the action retains the original record and records the moderating user
and timestamp. Moderators can remove visible content on withdrawn
services. There is no automatic deletion or external notification.

The web layer must obtain the actor from its authenticated session, check
CSRF for writes, and escape all rendered comment text. The repository
checks catalog visibility and role itself. Reports do not change checks,
status, uptime, incidents, or Health Score.
