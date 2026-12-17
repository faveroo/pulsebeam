# AGENTS.md — Pulsebeam

These are repository-wide instructions for automated coding agents and contributors. Read them before planning, editing or reviewing code in this repository.

## Required reading

- [Security and performance guidelines](docs/security-performance-guidelines.md) — mandatory for every change.
- [Design guidelines](docs/design-guidelines.md) — mandatory for user-facing, rendering, CSS, JavaScript and screenshot changes.
- [Contributing](CONTRIBUTING.md), [architecture](docs/architecture.md) and the relevant feature/deployment documentation.

## Non-negotiable priorities

1. Security and privacy first, always.
2. Correctness, reliability and maintainability.
3. Measured performance and resource efficiency.
4. Usability and visual polish within those constraints.

Never weaken access controls, TLS, validation, cryptography, CSRF protection, CSP, isolation, redaction or tests to improve performance or make a feature easier. Never leak credentials or private data. Fail closed and report a blocker if a safe implementation cannot be verified. Preserve the private My Pulsebeam and explicitly shared Status boundaries and single self-hosted deployment.

## Working agreement

- Inspect the current branch, existing changes, requirements and affected architecture before editing. Do not overwrite unrelated work.
- Use focused branches from current `main`, small coherent conventional commits and reviewable PRs. If delegating, isolate workspaces and coordinate dependencies to avoid conflicts.
- Use Gleam/OTP, PostgreSQL and existing repository-native rendering patterns. Do not introduce unnecessary dependencies or unrelated redesigns.
- Develop and test with isolated disposable databases, synthetic endpoints and fake credentials only. Never run tests, benchmarks, migrations or write requests against production without separate authorization. Do not commit secrets or local environment files.
- Preserve migrations and backward compatibility. When changing behavior, add positive and negative regression tests; update user/operator documentation and relevant real-app screenshots.
- For UI work, keep the fixed graphite dark theme, SVG-plus-text status indicators, failure-first data hierarchy and responsive/accessibility requirements. Follow the shared visual system rather than inventing new styling.
- Run `gleam format --check`, `gleam check`, `gleam test` and relevant HTTP, migration, Compose and browser checks. Report exact results and any unverified limitation. Do not weaken tests or merge known regressions.
- Attach before/after measurements for a performance claim. Security is not negotiable, even if a faster alternative is available.
- Open a PR with the required review checklist. Merge only when authorized and required CI is green. Clean up only branches confirmed merged and no longer needed.

See [local development](docs/development.md) for safe test setup and [visual system](docs/visual-system.md) for the design rationale.
