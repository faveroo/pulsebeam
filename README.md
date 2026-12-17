# PulseBeam

PulseBeam is a self-hosted HTTP monitoring platform built with **Gleam** and the
**BEAM**. It tracks uptime and latency in PostgreSQL, detects incidents, and
shows monthly Health Scores. Teams can browse a public catalog or keep their
own endpoints private.

**Current version: v1.0.** Follow the [Docker Compose self-hosting guide](docs/self-hosting.md)
to start the monitor, web application, and database.

## Screenshots

Actual PulseBeam screens captured in an isolated local instance with
fictional services and seeded monitoring history. These are demonstration
screens, not a live status page.
Status badges pair inline SVG icons with text. Pulsebeam uses one dark operator console, independent of OS preferences and usable without JavaScript. CSS animations respect reduced-motion settings. See the [visual system](docs/visual-system.md).

### Deployment profiles

- **Self-hosted:** private dashboard by default, with an optional Status page
  for your own installation. See [self-hosting](docs/self-hosting.md).
- **Official hosted profile:** the same application with public Status and
  signup by invitation. See [hosted deployment](docs/hosted.md).

### Shared Status page (optional for self-hosting)

![Public PulseBeam catalog with arrow, pause, and no-data status badges](docs/screenshots/community-catalog.png)

### Service history and Health Score

<details>
<summary>Expand the full service detail</summary>

![Checkout service detail with uptime, average latency, recent checks, and a six-month Health Score chart](docs/screenshots/service-health.png)

</details>

### My PulseBeam

<details>
<summary>See the sign-in screen</summary>

![Pulsebeam dark sign-in form](docs/screenshots/login-dark.png)

</details>

![Signed-in PulseBeam dashboard in dark mode, with service failures and stale observations prioritized](docs/screenshots/my-pulsebeam.png)

![Private service detail with HTTP diagnostics, 24-hour metrics and recent checks](docs/screenshots/private-monitor-detail.png)

<details>
<summary>Configure a custom HTTP request</summary>

![Private HTTP request editor with POST, payload and response assertion](docs/screenshots/private-request-editor.png)

![JSON field validation form](docs/screenshots/json-response-validation.png)

![Authenticated request with masked Bearer Token](docs/screenshots/authenticated-json-monitor.png)

![HTTP 200 responses with distinct JSON failure diagnoses](docs/screenshots/json-diagnostics.png)

![Monitor validation error preserving safe form fields](docs/screenshots/monitor-validation.png)

</details>

The private dashboard prioritizes failures, stale observations, and missing data. An enabled monitor is marked stale when the latest observation is older than two configured intervals plus 60 seconds; stale results do not imply a new outage.

<details>
<summary>See the mobile layout</summary>

<img src="docs/screenshots/community-mobile.png" width="390" alt="Mobile shared Status list with labeled SVG status badges">

<img src="docs/screenshots/my-pulsebeam-mobile.png" width="390" alt="Mobile private monitor inventory with prioritized diagnostics">

</details>

## Product vision

PulseBeam is designed around one shared Monitoring Engine and two experiences:

- **Status** — an optional [shared page](docs/self-hosting.md#optional-shared-status-page) on your instance for services an administrator publishes. New self-hosted installations start private.
- **My PulseBeam** — a private area where users can monitor endpoints they own without publishing them to Status.

Both experiences use the same monitoring history; private services only appear in their owners’ accounts. See the [Product Vision](docs/vision.md) and [Requirements](docs/requirements.md).

## What is implemented

### Private HTTP monitors and operational dashboard

- Problems and stale observations appear first, with the latest HTTP result,
  latency, check time and a specific diagnostic.
- Private service details show 24-hour uptime, mean latency and a trend of
  recent checks, including a timestamped history.
- Configure GET, HEAD or POST, an optional POST payload and Content-Type,
  expected HTTP status and an optional literal or structural JSON response assertion.
- Private monitors can authenticate to approved HTTPS endpoints using an encrypted, write-only [Bearer Token](docs/bearer-tokens.md).
- POST monitors repeat automatically and require explicit authorization.
  See [Custom HTTP monitors](docs/http-monitors.md) for limits and safe setup.
- Managed requests revalidate approved HTTPS destinations at every check,
  disable redirects and bound network response sizes and deadlines.
- Each installation admits up to 64 active monitors and 100 favorites per
  account; optional bounded history retention is disabled by default.

### Monitoring core (v0.1 — completed)

- Service creation, validation, stable identity, visibility (Community/Private), and enabled state.
- HTTP checks recording the response status, check timestamp, and measured latency.
- UP/DOWN classification based on each service's expected HTTP status.
- Explicit outcomes for timeouts, connection failures, and invalid requests/responses.
- In-memory check history, including service and time-range queries.
- Uptime calculations for defined periods.

### PostgreSQL persistence (v0.2)

- PostgreSQL adapters through [`pog`](https://hexdocs.pm/pog/).
- `ServiceRepository`: insert, update, lookup by ID, and list persisted services.
- `ServiceCheckRepository`: store observations, fetch history by service, and query inclusive time ranges.
- Preservation of service identity, timestamps, UP/DOWN status, HTTP responses, latency, and failure reasons when reconstructing domain values.
- Newest-first history ordering, with deterministic tie-breaking for identical timestamps.
- SQL migrations for `services` and `service_checks`, including constraints and a history index.
- Domain and PostgreSQL integration tests, with transaction rollbacks for database isolation.

On `gleam run`, enabled services are reloaded from PostgreSQL and old history stays available. Malformed service records are skipped, with a warning, without hiding healthy configurations.

### Replaceable HTTP and clock infrastructure (v0.2 — implemented in #18)

- `HttpTransport` and `Clock` ports decouple monitoring execution from concrete network and time APIs.
- `monitoring/checker.run()` coordinates checks with injected dependencies; `monitoring/live.run()` composes the real adapters.
- `service_check.from_result()` handles HTTP outcomes and UP/DOWN classification without accessing the network or system clock.
- The real HTTP adapter uses Gun with bounded response streaming and translates errors into domain error variants.
- `checked_at` uses calendar time; elapsed request latency uses a monotonic BEAM clock.
- Unit tests use fake ports, while real HTTP integration tests use a local loopback test server rather than public internet services.

### Automatic monitoring runtime (v0.2 — implemented in #19, merged via PR #30)

- On startup, `pulsebeam.main()` loads stored Services and schedules enabled ones; the first check fires immediately.
- Each service runs an independent scheduler, HTTP checker, persister and completion relay using Gleam/BEAM processes.
- The scheduler honors `interval_seconds` and skips ticks while a previous check is still awaiting persistence, so slow checks do not build an unbounded per-service queue.
- The pipeline writes results to PostgreSQL, and the application receives persistence outcomes.
- Graceful runtime shutdown uses ordered downstream barriers from scheduler to consumer to persister, allowing in-flight work to finish before shutdown.
- The application reconciles persisted configuration every five seconds after the previous refresh. Enable, disable and check-setting changes do not require a restart.
- When a component exits, the next refresh retires the dead pipeline and restarts that service without restarting other monitors. A failed database read does not stop healthy monitors.
- GitHub Actions runs formatting, compilation, and the full suite with a dedicated PostgreSQL service.

## What's next

The v1.0 platform brings together the public catalog, private monitoring, in-app alerts and moderation. This release runs **one monitor instance per database**; it has no leader election, durable queue for interrupted checks or application-wide graceful shutdown. Managed monitors require an approved HTTPS destination. Existing installations must review approved hosts and trusted operator records before upgrading; see [managed egress and upgrade](docs/managed-egress.md). Restrict monitor network access and follow the [deployment security guide](docs/deployment-security.md).

Use the web UI for the public catalog, owner-only dashboards, favorites, in-app alerts, comments, and failure reports.

## Technology

| Layer | Technology |
| --- | --- |
| Language / runtime | Gleam / Erlang OTP (BEAM) |
| HTTP checks | `gleam_http`, Gun, replaceable transport port |
| Database | PostgreSQL 17 |
| Database client | `pog` |
| Tests | `gleeunit` and PostgreSQL integration tests |
| Development environment | GitHub Codespaces / Docker |

## Getting started

### Docker development environment

With Docker Desktop running, start the Gleam/Erlang development container and
PostgreSQL from the repository root (works in PowerShell and Unix shells):

```sh
docker compose up -d --build --wait
```

Run the application to start **continuous monitoring** of enabled Services from
the development database (`pulsebeam`):

```sh
docker compose exec dev gleam run
```

The first check runs immediately. Further checks follow each Service's
`interval_seconds`. The application keeps running and reports persistence
outcomes. Press Ctrl+C to end this interactive session.

Run the test suite **separately**, explicitly selecting the test database
(`pulsebeam_test`) so test data never mixes with development monitoring:

```sh
docker compose exec -e PULSEBEAM_DATABASE_URL="postgresql://pulsebeam:pulsebeam@postgres:5432/pulsebeam_test?sslmode=disable" dev gleam test
```

To open a shell in the development container, use `docker compose exec dev sh`.
The source directory is mounted at `/workspace`, so edits are visible without
rebuilding the container. On first startup, both `pulsebeam` and
`pulsebeam_test` are created and migrated.

An empty database starts no checks. To register a demo endpoint or disable it
while PulseBeam is running, see [Register and manage a service](docs/development.md#register-and-manage-a-service).

See [Local Development](docs/development.md#docker-development-environment-recommended)
for detailed setup, migration and database lifecycle instructions.

### Requirements

- Gleam 1.19 or newer
- Erlang/OTP 28
- Compatible Rebar3
- Docker

From the repository root:

```bash
gleam deps download
```

Start a **local development-only** PostgreSQL instance:

```bash
docker run -d \
  --name pulsebeam-postgres \
  -e POSTGRES_USER=pulsebeam \
  -e POSTGRES_PASSWORD=pulsebeam \
  -e POSTGRES_DB=pulsebeam \
  -p 127.0.0.1:5432:5432 \
  -v pulsebeam_pgdata:/var/lib/postgresql/data \
  postgres:17-alpine
```

If you already created this container, use `docker start pulsebeam-postgres` instead. The following setup commands are intended for **new databases**; the SQL migrations are not designed for repeated application.

Create the dedicated integration-test database:

```bash
docker exec pulsebeam-postgres \
  createdb -U pulsebeam -O pulsebeam pulsebeam_test
```

Apply both migrations in order to the development database:

```bash
for migration in db/migrations/*.sql; do
  docker exec -i pulsebeam-postgres \
    psql -v ON_ERROR_STOP=1 -U pulsebeam -d pulsebeam < "$migration" || exit 1
done
```

And to the test database:

```bash
for migration in db/migrations/*.sql; do
  docker exec -i pulsebeam-postgres \
    psql -v ON_ERROR_STOP=1 -U pulsebeam -d pulsebeam_test < "$migration" || exit 1
done
```

Run the test suite against the dedicated test database:

```bash
export PULSEBEAM_DATABASE_URL="postgresql://pulsebeam:pulsebeam@127.0.0.1:5432/pulsebeam_test?sslmode=disable"

gleam format --check
gleam test
```

To start the application from the host (for example, in Codespaces), target
the development database instead:

```bash
PULSEBEAM_DATABASE_URL="postgresql://pulsebeam:pulsebeam@127.0.0.1:5432/pulsebeam?sslmode=disable" gleam run
```

**Important:** these credentials are only for local development. Never point
integration tests at a development or production database. Ensure both databases
have the required migrations applied before running the commands.

For setup details, troubleshooting, and current limitations, see [Local Development](docs/development.md).

## Architecture

PulseBeam keeps persistence contracts separate from the PostgreSQL implementation:

```text
src/pulsebeam/
├── service.gleam
├── service_check.gleam
├── check_history.gleam
├── uptime.gleam
├── monitoring/
│   ├── ports.gleam
│   ├── checker.gleam
│   ├── live.gleam
│   ├── schedule.gleam
│   ├── scheduler.gleam
│   ├── check_consumer.gleam
│   ├── check_persister.gleam
│   ├── completion_relay.gleam
│   ├── runtime.gleam
│   ├── bootstrap.gleam
│   ├── controller.gleam
│   └── reconciler.gleam
├── repository/
│   ├── persistence_error.gleam
│   ├── service_repository.gleam
│   └── service_check_repository.gleam
└── infrastructure/
    ├── clock/
    │   └── system.gleam
    ├── http/
    │   └── transport.gleam
    └── postgres/
        ├── connection.gleam
        ├── service_repository.gleam
        └── service_check_repository.gleam
```

Domain types do not depend on PostgreSQL or SQL. The PostgreSQL adapters translate between database rows and domain values and map storage failures into PulseBeam persistence errors.

HTTP transport and clock access are implemented in infrastructure adapters. The controller reconciles the desired configuration with active pipelines and retires failed workers before retrying a service. Committed checks survive restarts; work interrupted before commit is not replayed.

For design details, see [Architecture](docs/architecture.md), [Persistence Architecture](docs/persistence.md), and [ADR-0003](docs/adr/0003-postgresql-persistence.md).

## Roadmap

| Milestone | Focus | Status |
| --- | --- | --- |
| v0.1 | Monitoring core: checks, in-memory history, uptime | Completed |
| v0.2 | Persistent monitoring, scheduling, BEAM concurrency | Completed |
| v0.3 | Metrics and average latency | Completed |
| v0.4 | Health Score | Completed |
| v0.5 | Web platform and API | Completed |
| v0.6 | My PulseBeam | Completed |
| v0.7 | Community | Completed |
| v0.8 | Favorites and alerts | Completed |
| v0.9 | Reports, comments, and moderation | Completed |
| v1.0 | Collaborative monitoring platform | Completed |

See the [Product Backlog](docs/backlog.md) for the detailed scope and acceptance criteria.

## Documentation

- [Self-hosting](docs/self-hosting.md): run web, monitor, and PostgreSQL together.
- [Managed egress and upgrade](docs/managed-egress.md): destination policy and existing monitor review.
- [Deployment security](docs/deployment-security.md): isolation, ingress and egress guardrails.
- [Public Web and API](docs/web.md): browse a read-only public catalog and history.
- [Health Score](docs/health-score.md): monthly score, coverage and CSV history.
- [Metrics CLI](docs/metrics.md): availability and average latency for 24h, 7d, and 30d.
- [Incident triage](docs/triage.md): read-only history rule and an offline demo.
- [Product Vision](docs/vision.md)
- [Requirements](docs/requirements.md)
- [Product Backlog](docs/backlog.md)
- [Architecture](docs/architecture.md)
- [Domain Model](docs/domain.md)
- [Persistence Architecture](docs/persistence.md)
- [Local Development](docs/development.md)

## Contributing

Contributors and automated agents must follow [AGENTS.md](AGENTS.md), the [design guidelines](docs/design-guidelines.md), and the [security and performance guidelines](docs/security-performance-guidelines.md). Security comes first. See [CONTRIBUTING.md](CONTRIBUTING.md) for the development and PR workflow.

## License

PulseBeam is released under the [MIT License](LICENSE).
