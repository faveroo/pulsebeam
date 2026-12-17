#!/usr/bin/env python3
"""Smoke test public HTTP routes against an explicitly disposable PostgreSQL DB."""

import base64
import hashlib
import json
import os
import re
import signal
import socket
import subprocess
import tempfile
import time
import urllib.error
import urllib.parse
import urllib.request
import uuid

writer = os.environ["PULSEBEAM_DATABASE_URL"]
reader = os.environ["PULSEBEAM_WEB_DATABASE_URL"]
if any(urllib.parse.urlsplit(url).path != "/pulsebeam_test" for url in (writer, reader)):
    raise SystemExit("This test requires an explicitly disposable pulsebeam_test database.")
if writer == reader:
    raise SystemExit("The web role must be separate from the fixture writer.")

public_id, private_id, missing_id, healthy_id, stale_id, stale_down_id, paused_id, empty_id = (str(uuid.uuid4()) for _ in range(8))


def psql(url, sql):
    return subprocess.run(
        ["psql", "--dbname", url, "-XAtq", "-v", "ON_ERROR_STOP=1"],
        input=sql,
        text=True,
        capture_output=True,
    )


def run_sql(sql):
    result = psql(writer, sql)
    if result.returncode:
        raise RuntimeError(result.stderr)


def request(host, path, expected, method="GET"):
    req = urllib.request.Request(host + path, method=method)
    try:
        response = urllib.request.urlopen(req, timeout=4)
    except urllib.error.HTTPError as error:
        response = error
    with response:
        assert response.status == expected, (path, response.status, expected)
        assert response.headers["Cache-Control"] == "no-store", path
        assert response.headers["X-Content-Type-Options"] == "nosniff", path
        body = response.read().decode("utf-8")
        policy = response.headers["Content-Security-Policy"]
        if response.headers.get_content_type() == "text/html":
            script, = re.findall(r"<script>(.*?)</script>", body, flags=re.S)
            digest = base64.b64encode(hashlib.sha256(script.encode()).digest()).decode()
            directives = {part.strip() for part in policy.split(";")}
            assert f"script-src 'sha256-{digest}'" in directives
            assert len([d for d in directives if d.startswith("script-src")]) == 1
        else:
            assert "script-src" not in policy
        return body


def test(host):
    html_catalog = request(host, "/status", 200)
    assert "Service status" in html_catalog
    assert "<html lang=en>" in html_catalog
    assert "href='/status' aria-current='location'" in html_catalog
    assert "href='/status' aria-current='location'" in request(host, "/status/" + stale_id, 200)
    assert request(host, "/", 200) == html_catalog == request(host, "/services", 200)
    assert "&lt;Probe &amp; Co&gt;" in html_catalog and "<Probe & Co>" not in html_catalog
    assert "private-hidden-web-fixture" not in html_catalog
    assert "class='service-card'" in html_catalog
    assert html_catalog.index(f"href='/status/{public_id}'") < html_catalog.index(f"href='/status/{healthy_id}'")
    assert "class='pb-icon' aria-hidden='true'" in html_catalog
    assert "prefers-reduced-motion:reduce" in html_catalog
    assert "color-scheme:dark" in html_catalog
    assert "color-scheme:light" not in html_catalog
    assert "theme-control" not in html_catalog and "pulsebeam.theme" not in html_catalog
    for state, label, drawing in (
        ("up", "Up", "M12 20V4"),
        ("down", "Down", "M12 4v16"),
        ("paused", "Paused", "M9 5v14m6-14v14"),
        ("no-data", "No data", "M8 12h8"),
    ):
        badge = re.search(
            rf"<span class='status status-{state}'>(<svg[^>]*>.*?</svg>)"
            rf"<span>{label}</span></span>",
            html_catalog,
        )
        assert badge and drawing in badge[1] and "aria-hidden='true'" in badge[1], state

    catalog = json.loads(request(host, "/api/v1/services", 200))
    assert public_id in {entry["id"] for entry in catalog["services"]}
    assert private_id not in {entry["id"] for entry in catalog["services"]}
    services = {entry["id"]: entry for entry in catalog["services"]}
    assert services[healthy_id]["status"] == "up"
    assert services[healthy_id]["freshness"] == "fresh"
    assert services[healthy_id]["last_observed_status"] == "up"
    for id, previous in ((stale_id, "up"), (stale_down_id, "down")):
        stale = services[id]
        assert stale["status"] == "unknown", stale
        assert stale["freshness"] == "stale"
        assert stale["last_observed_status"] == previous
        assert "interval_seconds" not in stale
        card = html_catalog.split(f"href='/status/{id}'", 1)[1].split("</li>", 1)[0]
        assert "status-stale" in card and "Last result:" in card
        stale_detail = request(host, "/status/" + id, 200)
        header = stale_detail.split("class='service-meta'", 1)[1].split("</div>", 1)[0]
        assert "status-stale" in header and "Last result:" in header
        report = json.loads(request(host, "/api/v1/services/" + id, 200))
        assert report["service"] == stale
        assert report["history"][0]["status"] == previous
    assert services[paused_id]["status"] == "paused"
    assert services[paused_id]["freshness"] == "paused"
    assert services[empty_id]["status"] == "unknown"
    assert services[empty_id]["freshness"] == "no_data"
    assert services[empty_id]["last_observed_status"] is None

    api = "/api/v1/services/"
    html = "/services/"
    data = json.loads(request(host, api + public_id + "?period=24h", 200))
    assert data["service"]["id"] == public_id
    assert data["service"]["last_checked_at"]
    assert data["total_checks"] == 2, data
    assert data["average_latency_ms"] == 60.0, data
    assert [check["latency_ms"] for check in data["history"]] == [80, 40]
    assert "no-public-url-data" not in json.dumps(data)

    detail = request(host, html + public_id + "?period=7d", 200)
    assert request(host, "/status/" + public_id + "?period=7d", 200) == detail
    assert "<th scope=col>Latency (ms)</th>" in detail
    assert "href='?period=7d' aria-current='page'" in detail
    assert "Monthly Health Score, 0 to 100" in detail
    assert "no-public-url-data" not in detail
    for route in (api, html):
        assert request(host, route + private_id, 404) == request(host, route + missing_id, 404)
        assert request(host, route + private_id + "?period=invalid", 400) == request(
            host, route + missing_id + "?period=invalid", 400
        )
    request(host, api + public_id + "?period=24h&period=7d", 400)
    request(host, api + "?page=0", 400)
    request(host, api + public_id, 405, "POST")


def main():
    if psql(reader, "SELECT url FROM services LIMIT 1;").returncode == 0:
        raise SystemExit("The web smoke-test role must not have permission to select services.url.")
    with socket.socket() as sock:
        sock.bind(("127.0.0.1", 0))
        port = sock.getsockname()[1]
    host = f"http://127.0.0.1:{port}"
    server = None
    with tempfile.TemporaryFile(mode="w+") as log:
        try:
            run_sql(
                f"""
                INSERT INTO services (id,name,url,expected_status,interval_seconds,visibility) VALUES
                ('{public_id}','<Probe & Co>','https://example.invalid/no-public-url-data',200,60,'community'),
                ('{private_id}','private-hidden-web-fixture','https://example.invalid/forbidden',200,60,'private'),
                ('{healthy_id}','A healthy fixture','https://example.invalid/healthy',200,60,'community'),
                ('{stale_id}','A stale Up fixture','https://example.invalid/stale',200,60,'community'),
                ('{stale_down_id}','A stale Down fixture','https://example.invalid/stale-down',200,60,'community'),
                ('{paused_id}','Paused stale fixture','https://example.invalid/paused',200,60,'community'),
                ('{empty_id}','Empty fixture','https://example.invalid/empty',200,60,'community');
                UPDATE services SET enabled=false WHERE id='{paused_id}';
                INSERT INTO service_checks (service_id,checked_at,status,http_status,latency_ms) VALUES
                ('{public_id}',now()-interval '2 minutes','up',200,40),
                ('{public_id}',now()-interval '1 minute','down',503,80),
                ('{private_id}',now()-interval '1 minute','up',200,99),
                ('{healthy_id}',now()-interval '1 minute','up',200,50),
                ('{stale_id}',now()-interval '6 minutes','up',200,55),
                ('{stale_down_id}',now()-interval '6 minutes','down',503,60),
                ('{paused_id}',now()-interval '6 minutes','up',200,62);
                """
            )
            server = subprocess.Popen(
                ["gleam", "run", "-m", "pulsebeam/web"],
                env={**os.environ, "PULSEBEAM_WEB_BIND": "127.0.0.1",
                     "PULSEBEAM_WEB_PORT": str(port), "PULSEBEAM_STATUS_ENABLED": "true"},
                stdout=log,
                stderr=log,
                start_new_session=True,
            )
            deadline = time.monotonic() + 40
            while time.monotonic() < deadline and server.poll() is None:
                try:
                    request(host, "/healthz", 200)
                    break
                except (OSError, AssertionError):
                    time.sleep(0.2)
            else:
                log.seek(0)
                raise RuntimeError("Web server did not become healthy: " + log.read())
            test(host)
            print("Public HTTP smoke test passed: catalog, bounded history, metrics, ACL and headers.")
        finally:
            if server is not None:
                try:
                    os.killpg(server.pid, signal.SIGTERM)
                except ProcessLookupError:
                    pass
                server.wait(timeout=10)
            run_sql(
                f"""
                DELETE FROM service_checks WHERE service_id IN ('{public_id}','{private_id}','{healthy_id}','{stale_id}','{stale_down_id}','{paused_id}','{empty_id}');
                DELETE FROM services WHERE id IN ('{public_id}','{private_id}','{healthy_id}','{stale_id}','{stale_down_id}','{paused_id}','{empty_id}');
                """
            )


if __name__ == "__main__":
    main()
