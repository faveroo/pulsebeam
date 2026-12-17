# PulseBeam

Self-hosted HTTP monitoring for your services and APIs, built with Gleam, the BEAM and PostgreSQL. **My PulseBeam** is a private monitoring dashboard; enable **Status** only when you want to share selected services from your own installation.

## Features

- Scheduled GET, HEAD and POST checks with HTTP status, latency, response-body/JSON assertions and optional encrypted Bearer tokens.
- Failure-first dashboard, check history, uptime, incidents and monthly Health Scores.
- Owner-only private monitors; optional shared Status page and JSON API.
- Operator-approved destinations, separate database roles and bounded monitoring resources.

## Screenshots

![My PulseBeam dashboard showing service failures and stale observations](docs/screenshots/my-pulsebeam.png)

![Private service detail showing HTTP diagnostics, metrics and recent checks](docs/screenshots/private-monitor-detail.png)

## Install

Requires Docker with Compose. Clone this repository, then from its root:

```sh
cp .env.selfhost.example .env.selfhost
# Edit .env.selfhost: generate distinct passwords and approve HTTPS destinations.
docker compose --env-file .env.selfhost -f compose.selfhost.yaml up -d --build
```

Open <http://127.0.0.1:8080/>. Registration and new Status sharing are disabled by default. Follow the [first-start guide](docs/self-hosting.md#first-start) to enroll an account, configure monitoring and safely share Status if needed. Review the [deployment security requirements](docs/deployment-security.md) before admitting other users or exposing the instance to a network.

## Documentation

- [Self-hosting, enrollment, Status and upgrades](docs/self-hosting.md)
- [Custom HTTP monitors](docs/http-monitors.md), [Bearer tokens](docs/bearer-tokens.md) and [managed egress](docs/managed-egress.md)
- [Status API](docs/web.md), [Health Score](docs/health-score.md), [incident triage](docs/triage.md) and [metrics](docs/metrics.md)
- [Development](docs/development.md), [architecture](docs/architecture.md), [product backlog](docs/backlog.md) and [contributing](CONTRIBUTING.md)

## License

[MIT](LICENSE).
