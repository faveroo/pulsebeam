# Synthetic triage comparison

This evaluation is separate from the Gleam prototype and production runtime.
The prototype reads snapshots. To test whether a model adds value beyond
better data, this experiment also gives it and an interval-based rule the
same bounded historical data. The original policy is represented by a
snapshot-only comparator mapped to the evaluation's action labels.

Each incident has three synthetic services and a fixed as-of time. The
historical reader is bounded to the fixture's six-minute window. Expected
actions and peers were defined before the blind run. Two incidents have
identical latest readings (all three return 503) but different onset
histories. The stronger rule compares last-Up/first-Down intervals, treats
intervals over 90 seconds as too coarse to infer overlap, and distinguishes
recovered, sparse, and missing observations. It was designed for this pilot,
so results are not a held-out measure of generalization.

## Results, 2026-12-14

| Approach | Correct next action | Correct coincident peers | Unsupported observations | Root cause claims | Reads |
| --- | ---: | ---: | ---: | ---: | ---: |
| Snapshot-only rule | 6/10 | 7/10 | 0 | 0 | 10 |
| History interval rule | 10/10 | 10/10 | 0 | 0 | 19 |
| OpenAI model, blind ChatGPT run | 10/10 | 10/10 | 0 | 0 | 20 |

The model was shown only the fixture tools and task instructions, not the
expected labels. The tool trace and structured answers are checked in. The
model requested both sources for all incidents, including the case with no
primary sample. A shared failure is an investigative lead, not a confirmed
root cause. The scorer checks that cited rows were observed, not that a full
incident narrative would be accurate.

This was one batch run through ChatGPT, not an API run. No comparable
model latency or API cost was measured. No real endpoint, production data,
database, or credential was used for this evaluation. On this pilot there
was no advantage over the history rule; start with deterministic intervals.

## Reproduce the scores

From the repository root, with Python 3:

```sh
python3 -m unittest discover -s eval/triage
python3 eval/triage/benchmark.py \
  --answers eval/triage/results/openai-blind-answers.json \
  --trace eval/triage/results/openai-blind-trace.jsonl
```

To run a new model evaluation using the OpenAI Responses API, set
`OPENAI_API_KEY` in your environment and run:

```sh
python3 eval/triage/benchmark.py --openai-model YOUR_MODEL_ID
```

Use a model that supports [Structured Outputs](https://developers.openai.com/api/docs/guides/structured-outputs).
This opt-in mode makes up to three billable requests per case and reports
token usage and elapsed time per case. It sends only synthetic observations
the model asks to read and does not send expected labels. The API loop was
checked with mocked transport; the live API was not called for the result
above.
