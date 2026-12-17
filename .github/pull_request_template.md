## Summary

Describe what this pull request changes and why.

## Related work

- Related issue:
- Related requirement(s):
- Related user story:

## Changes

-

## Security first (required)

- [ ] I reviewed [AGENTS.md](https://github.com/faveroo/pulsebeam/blob/main/AGENTS.md) and the [security and performance guidelines](https://github.com/faveroo/pulsebeam/blob/main/docs/security-performance-guidelines.md).
- [ ] No authorization, privacy, TLS, CSRF, CSP, redaction, validation or isolation regression; no secrets or production data included.
- [ ] Relevant trust-boundary changes have negative security tests; migration/deployment assumptions and known risks are documented.

Security must not be weakened to achieve speed, convenience or a passing test. Explain each non-applicable check below.

## Performance and correctness

- [ ] Relevant success/failure and regression tests were added or updated.
- [ ] Resource/query/response limits and concurrency semantics remain bounded.
- [ ] Any performance claim has a reproducible baseline and before/after evidence, including workload, scale and limitations (or is explicitly marked unverified).

## Design and accessibility (UI changes)

- [ ] I followed the [design guidelines](https://github.com/faveroo/pulsebeam/blob/main/docs/design-guidelines.md) and shared visual system; Pulsebeam remains dark-only.
- [ ] Real app validated at 1440, 768, 390 and 320 CSS pixels, including keyboard focus, contrast, relevant data states and reduced motion.
- [ ] Updated affected README screenshots using only isolated synthetic data.

## Validation

- [ ] Documentation updated when applicable.
- [ ] `gleam format --check`, `gleam check` and `gleam test` pass for source changes.
- [ ] Relevant HTTP smoke, triage, migration and Compose tests pass on disposable environments.
- [ ] Required CI is green before merge.

## Evidence and notes

Record checks run and exact results, security review findings, before/after measurements (if applicable), screenshots, non-applicable checks with reasons, trade-offs, unverified limitations and follow-up work. Do not include sensitive data.
