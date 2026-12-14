"""Exercise the real Gleam CLI against ten fixture histories in a test-only database."""
import json
import os
import subprocess
from datetime import datetime, timezone
from urllib.parse import urlparse
from uuid import uuid4

from tool import HERE, load_incidents

MESSAGES = {
    "inspect_target": "investigue o alvo primeiro",
    "inspect_shared": "verifique dependências compartilhadas",
    "split_incidents": "investigue separadamente",
    "get_evidence": "colete mais verificações",
    "check_recovery": "confirme se a recuperação",
    "no_failure": "nenhuma falha",
}
ANCHOR = 1_800_000_000
STAMP = datetime.fromtimestamp(ANCHOR, timezone.utc).isoformat()


def sql(database, query):
    return subprocess.check_output(["psql", database, "-XAt", "-v", "ON_ERROR_STOP=1"], input=query, text=True, timeout=10)


def main():
    seed_url = os.environ["PULSEBEAM_DATABASE_URL"]
    read_url = os.environ["PULSEBEAM_TRIAGE_DATABASE_URL"]
    if urlparse(seed_url).path != "/pulsebeam_test" or urlparse(read_url).path != "/pulsebeam_test":
        raise SystemExit("Refusing to seed anything other than pulsebeam_test")
    # Check the separate account cannot modify monitored history.
    rights = sql(read_url, """
SELECT has_table_privilege('service_checks','SELECT'),
       has_table_privilege('service_checks','INSERT'),
       has_table_privilege('service_checks','UPDATE'),
       has_table_privilege('service_checks','DELETE');
""").strip()
    if rights != "t|f|f|f":
        raise SystemExit("Triaging requires a SELECT-only role for this integration test")
    expected = json.loads((HERE / "expected.json").read_text())
    for case_id, case in load_incidents().items():
        ids = {name: str(uuid4()) for name in case["history"]}
        selected = ", ".join(f"'{service_id}'" for service_id in ids.values())
        statements = ["BEGIN;"]
        for name, rows in case["history"].items():
            service_id = ids[name]
            statements.append(f"INSERT INTO services (id,name,url,expected_status,interval_seconds,visibility)"
                              f" VALUES ('{service_id}','Triage test','https://example.invalid',200,60,'private');")
            for row in rows or []:
                code, at = row["http"], row["time_s"]
                if type(code) is not int or not 100 <= code <= 599 or type(at) is not int:
                    raise ValueError("malformed fixture check")
                status = "up" if code == 200 else "down"
                statements.append(f"INSERT INTO service_checks (service_id,checked_at,status,http_status)"
                                  f" VALUES ('{service_id}',to_timestamp({ANCHOR + at}),'{status}',{code});")
        statements.append("COMMIT;")
        # Fixture null (query unavailable) becomes zero rows in this end-to-end
        # test. Both are unusable; the unit tests distinguish unavailable rows.
        try:
            sql(seed_url, "\n".join(statements))
            report = subprocess.check_output(
                ["gleam", "run", "-m", "pulsebeam/triage/cli", "--", ids["checkout"], STAMP,
                 ids["search"], ids["catalog"]], text=True, timeout=15,
            )
            gold = expected[case_id]
            if "Próximo passo: " + MESSAGES[gold["action"]] not in report:
                raise AssertionError(f"{case_id} action mismatch: {report}")
            aligned = sorted(name for name, service_id in ids.items()
                             if f"Início compatível: {service_id}" in report)
            if aligned != gold["coincident_peers"]:
                raise AssertionError(f"{case_id} co-onset mismatch: {report}")
            print(f"{case_id} {gold['action']}", flush=True)
        finally:
            sql(seed_url, f"BEGIN; DELETE FROM service_checks WHERE service_id IN ({selected});"
                          f" DELETE FROM services WHERE id IN ({selected}); COMMIT;")


if __name__ == "__main__":
    main()
