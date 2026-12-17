#!/usr/bin/env python3
"""Check exact locked Hex package versions against OSV, fail closed."""
import json
import pathlib
import sys
import tomllib
import urllib.request

MAX_RESPONSE = 2 * 1024 * 1024


def main():
    manifest = pathlib.Path(__file__).resolve().parents[1] / "manifest.toml"
    with manifest.open("rb") as source:
        packages = tomllib.load(source)["packages"]
    if not packages or any(p.get("source") != "hex" for p in packages):
        raise ValueError("Expected nonempty Hex-only lockfile; review other sources")
    queries = [
        {"package": {"name": p["name"], "ecosystem": "Hex"}, "version": p["version"]}
        for p in packages
    ]
    request = urllib.request.Request(
        "https://api.osv.dev/v1/querybatch",
        data=json.dumps({"queries": queries}).encode(),
        headers={"Content-Type": "application/json"},
    )
    with urllib.request.urlopen(request, timeout=30) as response:
        body = response.read(MAX_RESPONSE + 1)
        if len(body) > MAX_RESPONSE:
            raise ValueError("OSV response exceeds audit budget")
    results = json.loads(body)["results"]
    if not isinstance(results, list) or len(results) != len(queries):
        raise ValueError("Incomplete OSV response")
    found = False
    for query, result in zip(queries, results):
        if not isinstance(result, dict) or set(result) - {"vulns"}:
            raise ValueError("Unexpected OSV result")
        for vulnerability in result.get("vulns", []):
            print(f"{query['package']['name']}@{query['version']}: {vulnerability['id']}")
            found = True
    print(f"Checked {len(queries)} locked Hex packages; matching advisories: {'yes' if found else 'none'}")
    return int(found)


if __name__ == "__main__":
    try:
        sys.exit(main())
    except Exception as error:
        print(f"OSV audit could not complete: {error}", file=sys.stderr)
        sys.exit(1)
