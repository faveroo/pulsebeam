"""Score bounded reads against fixed synthetic triage labels; optional OpenAI API runner."""
import argparse
import json
import os
import statistics
import time
import urllib.error
import urllib.request
from pathlib import Path

from tool import HERE, TOOLS, load_incidents

ACTIONS = [
    "inspect_target", "inspect_shared", "split_incidents",
    "get_evidence", "check_recovery", "no_failure",
]
SERVICES = ("checkout", "search", "catalog")
MAX_ONSET_WIDTH = 90  # seconds; deliberately explicit for the interval rule


def observed(row):
    return row["state"] == "observed"


def recent_rows(latest):
    return [{"service": name, "http": row["http"], "time_s": row["time_s"]}
            for name, row in latest.items() if observed(row)]


def onset(history):
    """Last Up / first Down in the current failure episode, not an exact onset."""
    if not history or history[-1]["http"] == 200:
        return None
    last_up = max((i for i, row in enumerate(history) if row["http"] == 200), default=-1)
    return (history[last_up]["time_s"] if last_up >= 0 else None,
            history[last_up + 1]["time_s"])


def report(action, peers, evidence):
    return dict(action=action, coincident_peers=sorted(peers), evidence=evidence,
                confirmed_root_cause=False)


def snapshot_rule(read):
    """Output of the original prototype's decision policy, mapped to eval actions."""
    latest = read("latest")
    focus = latest["checkout"]
    if not observed(focus):
        return report("get_evidence", [], [])
    if focus["http"] == 200:
        return report("no_failure", [], recent_rows({"checkout": focus}))
    peers = {k: v for k, v in latest.items() if k != "checkout" and observed(v)}
    failures = [k for k, v in peers.items() if v["http"] != 200]
    action = "inspect_shared" if failures else ("inspect_target" if peers else "get_evidence")
    return report(action, failures, recent_rows(latest))


def interval_rule(read):
    """Stronger deterministic comparator allowed the same two reads as the model."""
    latest = read("latest")
    focus = latest["checkout"]
    if not observed(focus):
        return report("get_evidence", [], [])
    history = read("history")
    evidence = [{"service": name, **row} for name, rows in history.items() for row in (rows or [])]
    if focus["http"] == 200:
        recovered = any(row["http"] != 200 for row in (history["checkout"] or []))
        return report("check_recovery" if recovered else "no_failure", [], evidence)
    primary = onset(history["checkout"])
    if not primary or primary[0] is None or primary[1] - primary[0] > MAX_ONSET_WIDTH:
        return report("get_evidence", [], evidence)
    peers = {k: v for k, v in latest.items() if k != "checkout" and observed(v)}
    if not peers:
        return report("get_evidence", [], evidence)
    aligned, separate, uncertain = [], [], False
    for name, peer in peers.items():
        if peer["http"] == 200:
            continue
        window = onset(history[name])
        if window is None or window[0] is None:
            uncertain = True
        elif window[1] <= primary[0]:
            separate.append(name)
        elif window[1] - window[0] <= MAX_ONSET_WIDTH and max(window[0], primary[0]) < min(window[1], primary[1]):
            aligned.append(name)
        else:
            uncertain = True
    action = ("split_incidents" if separate else "inspect_shared" if aligned
              else "get_evidence" if uncertain else "inspect_target")
    return report(action, aligned, evidence)


def run_rules(fixtures, rule):
    results, traces, timing_ms = {}, {}, {}
    for case, data in fixtures.items():
        trace = []
        def read(tool):
            trace.append(tool)
            return data[tool]
        begin = time.perf_counter()
        results[case] = rule(read)
        timing_ms[case] = (time.perf_counter() - begin) * 1000
        traces[case] = trace
    return results, traces, timing_ms


def permissible_rows(data, reads):
    rows = []
    if "latest" in reads:
        rows += recent_rows(data["latest"])
    if "history" in reads:
        rows += [{"service": name, **row}
                 for name, history in data["history"].items() for row in (history or [])]
    return rows


def score(fixtures, expected, results, traces):
    if set(results) != set(fixtures):
        raise ValueError("results must cover exactly the declared cases")
    cases = {}
    for case, answer in results.items():
        reads = traces.get(case, [])
        if len(reads) > 2 or len(set(reads)) != len(reads) or any(r not in TOOLS for r in reads):
            raise ValueError(f"invalid tool trace for {case}")
        gold = expected[case]
        action_correct = answer["action"] == gold["action"]
        peers_correct = sorted(answer["coincident_peers"]) == gold["coincident_peers"]
        supported = permissible_rows(fixtures[case], reads)
        unsupported = sum(e not in supported for e in answer["evidence"])
        root = answer["confirmed_root_cause"]
        if type(root) is not bool:
            raise ValueError("confirmed_root_cause must be boolean")
        cases[case] = dict(action=answer["action"], expected=gold["action"],
                           action_correct=action_correct, peers_correct=peers_correct,
                           unsupported_observations=unsupported, root_cause_claim=root, reads=len(reads))
    return dict(
        actions_correct=sum(c["action_correct"] for c in cases.values()),
        peers_correct=sum(c["peers_correct"] for c in cases.values()),
        joint_correct=sum(c["action_correct"] and c["peers_correct"] for c in cases.values()),
        unsupported_observations=sum(c["unsupported_observations"] for c in cases.values()),
        root_cause_claims=sum(c["root_cause_claim"] for c in cases.values()),
        reads=sum(c["reads"] for c in cases.values()),
        cases=cases,
    )


def read_trace(path):
    trace = {}
    for line in path.read_text().splitlines():
        item = json.loads(line)
        trace.setdefault(item["case"], []).append(item["tool"])
    return trace


def schema_object(properties):
    return {"type": "object", "properties": properties,
            "required": list(properties), "additionalProperties": False}


SCHEMA = schema_object({
    "step": {"type": "string", "enum": ["latest", "history", "finish"]},
    "answer": schema_object({
        "action": {"type": "string", "enum": ACTIONS},
        "coincident_peers": {"type": "array", "items": {"type": "string", "enum": ["catalog", "search"]}},
        "evidence": {"type": "array", "items": schema_object({
            "service": {"type": "string", "enum": list(SERVICES)},
            "time_s": {"type": "integer"}, "http": {"type": "integer"}})},
        "confirmed_root_cause": {"type": "boolean"},
    }),
})
INSTRUCTIONS = """Triage a synthetic incident. checkout is the focus, search and catalog are peers.
200 = Up; 503 = Down. Time is seconds relative to t=0. Decisions: read latest or history, or finish.
Do not repeat a read; at most two. Use dummy answer fields on read steps, they are ignored.
On finish cite only exact rows seen. Timing cannot confirm root cause.
Actions: inspect_target if focus alone is failing among usable peers; inspect_shared for well-supported
co-onset without a separate earlier incident; split_incidents if any clearly earlier peer failure;
get_evidence if evidence is missing or onset too uncertain; check_recovery if focus was down then
recovered; no_failure if focus has no observed failure in the evidence. Include coincident peers
only if evidence supports aligned onset, not merely identical current status."""


def openai_step(key, model, context):
    body = {"model": model, "store": False, "max_output_tokens": 1600,
            "instructions": INSTRUCTIONS, "input": json.dumps(context),
            "text": {"format": {"type": "json_schema", "name": "triage_step", "strict": True, "schema": SCHEMA}}}
    request = urllib.request.Request("https://api.openai.com/v1/responses",
                                     json.dumps(body).encode(),
                                     {"Authorization": f"Bearer {key}", "Content-Type": "application/json"})
    try:
        with urllib.request.urlopen(request, timeout=35) as response:
            payload = json.load(response)
    except urllib.error.HTTPError as error:
        raise RuntimeError(f"OpenAI Responses API returned HTTP {error.code}") from None
    texts = [content["text"] for item in payload.get("output", []) if item.get("type") == "message"
             for content in item.get("content", []) if content.get("type") == "output_text"]
    if payload.get("status") != "completed" or len(texts) != 1:
        raise RuntimeError("OpenAI response was incomplete or did not contain a structured result")
    return json.loads(texts[0]), payload.get("usage", {}), payload.get("model", model)


def run_api(fixtures, model, key, step=openai_step):
    answers, traces, telemetry = {}, {}, {}
    for case, data in fixtures.items():
        transcript, usage = {}, {"input_tokens": 0, "output_tokens": 0}
        start = time.perf_counter()
        for _ in range(3):
            reply, tokens, actual_model = step(key, model, {"case": case, "observations": transcript})
            for name in usage:
                usage[name] += tokens.get(name, 0)
            decision = reply["step"]
            if decision == "finish":
                answers[case], traces[case] = reply["answer"], list(transcript)
                telemetry[case] = dict(model=actual_model, seconds=time.perf_counter() - start, **usage)
                break
            if decision not in TOOLS or decision in transcript or len(transcript) >= 2:
                raise ValueError(f"invalid OpenAI decision for {case}: {decision}")
            transcript[decision] = data[decision]
        else:
            raise ValueError(f"OpenAI did not finish within three steps for {case}")
    return answers, traces, telemetry


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    model = parser.add_mutually_exclusive_group()
    model.add_argument("--answers", type=Path, help="pre-recorded blind model answers")
    model.add_argument("--openai-model", help="optional API arm; requires OPENAI_API_KEY")
    parser.add_argument("--trace", type=Path, help="read trace for pre-recorded answers")
    args = parser.parse_args()
    if bool(args.trace) != bool(args.answers):
        parser.error("--answers and --trace must be paired")
    fixtures = load_incidents()
    expected = json.loads((HERE / "expected.json").read_text())
    output = {}
    for name, rule in (("snapshot_rule", snapshot_rule), ("interval_rule", interval_rule)):
        results, traces, timings = run_rules(fixtures, rule)
        output[name] = score(fixtures, expected, results, traces)
        output[name]["median_local_ms"] = statistics.median(timings.values())
    if args.answers:
        output["openai_blind"] = score(fixtures, expected, json.loads(args.answers.read_text()), read_trace(args.trace))
    if args.openai_model:
        key = os.environ.get("OPENAI_API_KEY")
        if not key:
            parser.error("set OPENAI_API_KEY in the environment; do not put it on the command line")
        results, traces, metrics = run_api(fixtures, args.openai_model, key)
        output["openai_api"] = score(fixtures, expected, results, traces)
        output["openai_api"]["telemetry"] = metrics
    print(json.dumps(output, indent=2))


if __name__ == "__main__":
    main()
