"""Read-only fixture tools. A local trace enforces the call budget."""
import argparse
import json
from pathlib import Path

HERE = Path(__file__).resolve().parent
BUDGET = 2
TOOLS = ("latest", "history")


def load_incidents():
    return json.loads((HERE / "incidents.json").read_text())


def read(case_id, tool, trace):
    fixtures = load_incidents()
    entries = [json.loads(line) for line in trace.read_text().splitlines()] if trace.exists() else []
    previous = [e["tool"] for e in entries if e["case"] == case_id]
    if len(previous) >= BUDGET or tool in previous:
        raise ValueError(f"repeated read or budget exhausted: {case_id} {tool}")
    with trace.open("a", encoding="utf-8") as output:
        print(json.dumps({"case": case_id, "tool": tool}), file=output)
    return fixtures[case_id][tool]


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("tool", choices=TOOLS)
    parser.add_argument("cases", nargs="+", choices=list(load_incidents()))
    args = parser.parse_args()
    print(json.dumps({case: read(case, args.tool, HERE / "trace.jsonl") for case in args.cases}))


if __name__ == "__main__":
    main()
