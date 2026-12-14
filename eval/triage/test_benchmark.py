import json
import tempfile
import unittest
from pathlib import Path

from benchmark import HERE, interval_rule, run_api, run_rules, score, snapshot_rule
from tool import load_incidents, read


class BenchmarkTest(unittest.TestCase):
    def setUp(self):
        self.fixtures = load_incidents()
        self.expected = json.loads((HERE / "expected.json").read_text())

    def test_identical_latest_readings_can_have_distinct_correct_actions(self):
        field = "latest"
        self.assertEqual(self.fixtures["P02"][field], self.fixtures["P03"][field])
        self.assertNotEqual(self.expected["P02"]["action"], self.expected["P03"]["action"])

    def test_reference_results(self):
        for rule, expected in ((snapshot_rule, 6), (interval_rule, 10)):
            answers, traces, _ = run_rules(self.fixtures, rule)
            self.assertEqual(score(self.fixtures, self.expected, answers, traces)["actions_correct"], expected)

    def test_citations_must_have_been_observed(self):
        answers, traces, _ = run_rules(self.fixtures, snapshot_rule)
        answers["P01"]["evidence"].append({"service": "checkout", "time_s": -120, "http": 200})
        self.assertEqual(score(self.fixtures, self.expected, answers, traces)["unsupported_observations"], 1)

    def test_read_budget_and_trace(self):
        with tempfile.TemporaryDirectory() as tmp:
            trace = Path(tmp) / "trace.jsonl"
            read("P01", "latest", trace)
            with self.assertRaises(ValueError):
                read("P01", "latest", trace)
            read("P01", "history", trace)
            self.assertEqual(len(trace.read_text().splitlines()), 2)

    def test_api_loop_never_sends_unrequested_evidence(self):
        observations = []
        def mock(_key, model, context):
            seen = dict(context["observations"])
            observations.append(seen)
            answer = dict(action="no_failure", coincident_peers=[], evidence=[], confirmed_root_cause=False)
            return (dict(step="finish" if seen else "latest", answer=answer), {"input_tokens": 10}, model)
        answers, traces, metrics = run_api({"P10": self.fixtures["P10"]}, "mock", "fake", step=mock)
        self.assertEqual(traces["P10"], ["latest"])
        self.assertEqual(observations, [{}, {"latest": self.fixtures["P10"]["latest"]}])
        self.assertEqual(metrics["P10"]["input_tokens"], 20)
        self.assertEqual(answers["P10"]["action"], "no_failure")

    def test_api_loop_rejects_duplicate_tool_calls(self):
        def mock(_key, model, _context):
            return {"step": "latest"}, {}, model
        with self.assertRaises(ValueError):
            run_api({"P01": self.fixtures["P01"]}, "mock", "fake", step=mock)


if __name__ == "__main__":
    unittest.main()
