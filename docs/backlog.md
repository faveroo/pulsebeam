# Product Backlog

This backlog records the initial epics, user stories, acceptance criteria, and delivery order for PulseBeam. Historical Community stories are now delivered through optional Status within the single self-hosted installation; My PulseBeam is the core experience.

## EPIC 01 — Monitoring Core

### US01 — Register service

**As a** user, **I want** to register a service or endpoint for monitoring, **so that** PulseBeam can track its availability.

Acceptance criteria:
- Name is required.
- URL is required.
- Expected HTTP status can be configured.
- Check interval can be configured.
- A new service starts enabled by default.
- Invalid input is rejected.

Related: RF01, RF02.

### US02 — Execute HTTP check

**As a** user, **I want** PulseBeam to check the service periodically, **so that** I know whether it is available.

Acceptance criteria:
- An HTTP request is executed.
- Returned HTTP status is recorded.
- Check time is recorded.
- Communication errors are handled.
- Failure of one service does not terminate the application.

Related: RF03, RF04, RF07, RF08.

### US03 — Measure latency

**As a** user, **I want** to see service response time, **so that** I can identify performance degradation.

Acceptance criteria:
- Request duration is measured.
- Result is stored in milliseconds.
- Missing latency is distinguishable from zero latency.

Related: RF05.

### US04 — Classify status

**As a** user, **I want** PulseBeam to classify a check as UP or DOWN, **so that** I do not need to interpret raw responses manually.

Acceptance criteria:
- Expected status received -> `UP`.
- Unexpected HTTP status -> `DOWN`.
- Timeout -> `DOWN`.
- DNS or connection error -> `DOWN`.
- Failure reason is preserved.

Related: RF06, RF08, RN01-RN04.

### US05 — Disable monitoring

**As a** service owner, **I want** to disable monitoring without deleting history, **so that** I can pause checks safely.

Acceptance criteria:
- Service can be disabled.
- Disabled services are not checked.
- Previous history remains available.

Related: RF09.

## EPIC 02 — Scheduler & Concurrency

### US06 — Monitor multiple services

**As a** user, **I want** multiple services monitored at the same time, **so that** PulseBeam can centralize monitoring.

Acceptance criteria:
- Multiple services can be active.
- One check does not block unrelated checks.
- Failure in one monitor does not terminate others.

Related: RF10, RNF03, RNF04.

### US07 — Schedule automatic checks

**As a** user, **I want** checks to run automatically, **so that** manual execution is unnecessary.

Acceptance criteria:
- Each service has a monitoring interval.
- Scheduler respects the interval.
- Disabled services are not scheduled.
- Slow checks do not prevent unrelated services from being checked.

## EPIC 03 — History & Metrics

### US08 — Store check history

Each check must preserve service, timestamp, status, HTTP status when available, latency when available, and error reason when present.

Related: RF11.

### US09 — Query history

Users must be able to retrieve the chronological history of a service and constrain the queried period.

Related: RF12.

### US10 — Calculate uptime

Availability must be calculated from recorded checks for periods such as 24h, 7d, and 30d. Insufficient data must produce `N/A`, not an assumed 100%.

Related: RF13, RF15, RN05, RN06.

### US11 — Calculate average latency

Users must be able to view average valid latency for defined periods.

Related: RF14, RF15.

## EPIC 04 — Health Score

### US12 — Calculate Health Score

Health Score must range from 0 to 100, use documented objective metrics, and return `N/A` when there is insufficient data. Community reports must not directly modify the score.

Related: RF17, RN10.

### US13 — Health Score history

Historical score values must be persistable or reproducible and usable by charts.

Related: RF18.

## EPIC 05 — My PulseBeam

### US14 — Create private endpoint

Authenticated users can create private endpoints that are not visible in public searches, rankings, or Community pages.

Related: RF19, RF20, RF23, RF24, RN08.

### US15 — Manage My PulseBeam

Authenticated users have a private area containing their services, current status, metrics, history, and editable monitoring settings.

Related: RF27-RF29.

## EPIC 06 — PulseBeam Community

### US16 — View public service

Visitors can access public service status, uptime, latency, history, Health Score, incidents, and Community information without authentication.

Related: RF21, RF22.

### US17 — Manage Community catalog

Authorized administrators can add validated public services while preventing inappropriate duplicates.

Related: RF43, RF46, RN09.

## EPIC 07 — Favorites & Alerts

### US18 — Favorite public service

Authenticated users can add/remove public services from favorites and view their followed services.

Related: RF30-RF32.

### US19 — Receive incident alert

PulseBeam detects transitions into and out of failure states, creates relevant incidents, and can notify interested users.

Related: RF33-RF36.

## EPIC 08 — Community Interaction

### US20 — Report possible failure

Authenticated users can report possible problems in public services. Reports include user, service, and timestamp and do not directly override automated status.

Related: RF38-RF40, RN07.

### US21 — Comment on public service

Authenticated users can comment on public services. Comments preserve author and time and can be moderated.

Related: RF37, RF41.

## EPIC 09 — Administration & Moderation

### US22 — Moderate Community content

Authorized administrators can moderate comments and reports.

Related: RF41, RF42, RF45.

# Delivery roadmap

## Stage 3 / v0.1 — Monitoring Core — COMPLETED

Completed on 2026-10-30 with 66 passing tests.

- [x] US01 Register service
- [x] US02 Execute HTTP check
- [x] US03 Measure latency
- [x] US04 Classify status
- [x] US08 Store check history
- [x] US09 Query history
- [x] US10 Calculate uptime

Implementation review and carried technical debt are documented in [Stage 3 Review](./stage-3-review.md).

## Stage 4 / v0.2 — Persistent Monitoring

Goal: turn the Stage 3 in-memory monitoring core into a durable BEAM runtime.

Delivered scope:
- choose and document the persistence approach;
- introduce persistence/repository boundaries;
- persist and restore Services with stable `ServiceId` values;
- persist `ServiceCheck` history;
- restore monitoring state after restart;
- US05 enforce disabled services at runtime;
- US06 monitor multiple services independently;
- US07 schedule checks automatically according to `interval_seconds`;
- use monotonic timing for latency;
- add integration tests for persistence, scheduling, concurrency, and restart recovery.

## v0.3 — Metrics — COMPLETED
- [x] US11 Calculate average latency for 24h, 7d, and 30d.
- [x] Expose sample counts and uptime alongside average latency in the read-only [metrics CLI](./metrics.md).

## v0.4 — Health Score — COMPLETED
- [x] US12 Calculate [monthly Health Score](./health-score.md).
- [x] US13 Reproduce historical monthly points from monitoring data.

## v0.5 — Web Platform — COMPLETED
- [x] Read-only [web and JSON access](./web.md) for public services, metrics and accessible history.

## v0.6 — My PulseBeam — COMPLETED
Authentication, private endpoints, and private management area.

## v0.7 — Community — COMPLETED
Public service catalog and Community service pages.

## v0.8 — Favorites & Alerts — COMPLETED
Favorite public services and incident notifications.

## v0.9 — Social — COMPLETED
Reports, comments, and moderation.

## v1.0 — Collaborative Monitoring Platform — COMPLETED
Consolidate Monitoring Engine, My PulseBeam, Community, metrics, alerts, and Community interaction into the first complete product release.


See the [self-hosting guide](./self-hosting.md) for the integrated v1.0 platform, scope, and operations.
