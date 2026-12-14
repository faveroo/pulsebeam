# Health Score v1 (release v0.4)

The score uses completed UTC calendar months. It is reproducible from stored
checks, uses no community signals, and returns `N/A` unless at least 70% of
the calendar days contain an observation (rounded up). This is minimum
coverage, not proof of continuous monitoring.

Let A = UP checks / recorded checks and L = min(1, 500 ms / average HTTP
latency). If the average is 500 ms or less (including a measured zero), L
is 1. The score is **100 × A × (0.8 + 0.2 × L)**. Availability therefore
bounds the score; fast errors cannot make a degraded service look healthy.
With sufficient coverage, all failures score zero even if none returned HTTP.
If UP checks exist but there is no measured HTTP latency, the score is
unavailable. A 90% available service with 1,000 ms average latency scores 81.

Use a dedicated read-only connection such as the metrics connection:

```sh
gleam run -m pulsebeam/health/cli -- SERVICO_UUID 6
```

The command reads `PULSEBEAM_METRICS_DATABASE_URL`, returns between one and
twelve completed monthly CSV points, and accepts an optional RFC3339 reference
time after the count. Each point includes the month, algorithm ID, score,
observed and required days, and number of checks. Points are reproducible
for the same history and formula; correcting historical check records can
change a past point. The formula is versioned so a later revision can be
distinguished from v1.
