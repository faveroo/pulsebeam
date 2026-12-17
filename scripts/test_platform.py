#!/usr/bin/env python3
"""Exercise v1 user-facing flows over real HTTP in a disposable test database."""
from concurrent.futures import ThreadPoolExecutor
from contextlib import contextmanager
import http.client
import os
import re
import signal
import socket
import subprocess
import tempfile
import time
from urllib.parse import urlencode, urlsplit
from uuid import uuid4

WRITER = os.environ["PULSEBEAM_DATABASE_URL"]
if urlsplit(WRITER).path != "/pulsebeam_test":
    raise SystemExit("Run only on a disposable pulsebeam_test database")
WEB_DB = os.environ.get("PULSEBEAM_WEB_DATABASE_URL", WRITER)
if urlsplit(WEB_DB).path != "/pulsebeam_test":
    raise SystemExit("Web DB must also be pulsebeam_test")


def sql(query):
    return subprocess.check_output(
        ["psql", "--dbname", WRITER, "-XAtq", "-v", "ON_ERROR_STOP=1"],
        text=True, input=query, timeout=12,
    ).strip()


def main():
    with socket.socket() as probe:
        probe.bind(("127.0.0.1", 0))
        port = probe.getsockname()[1]
    local_origin = f"http://127.0.0.1:{port}"
    secure_origin = "https://pulsebeam.example.invalid"
    origin = local_origin
    prefix = "test_" + uuid4().hex[:10]
    names = [prefix + suffix for suffix in ("a", "b", "admin")]
    host = prefix.replace("_", "-") + ".example.invalid"
    target = "https://" + host + "/"
    label = f"Public {prefix}"

    class Client:
        def __init__(self):
            self.cookie = ""

        def call(self, path, status, form=None, own_origin=True, location=None):
            return self.exchange(path, status, form, own_origin, location)[1]

        def exchange(self, path, status, form=None, own_origin=True, location=None):
            headers = {}
            if self.cookie:
                headers["Cookie"] = self.cookie
            payload = None
            if form is not None:
                payload = urlencode(form)
                headers.update({"Origin": origin if own_origin else "http://example.invalid",
                                "Content-Type": "application/x-www-form-urlencoded"})
            c = http.client.HTTPConnection("127.0.0.1", port, timeout=6)
            try:
                c.request("GET" if form is None else "POST", path, payload, headers)
                r = c.getresponse()
                body = r.read().decode()
                expected = status if isinstance(status, tuple) else (status,)
                assert r.status in expected, (path, expected, r.status)
                if location is not None:
                    assert r.getheader("Location") == location, (path, r.getheader("Location"))
                if path == "/login" and form is None:
                    # With no-referrer, real browsers send Origin: null on
                    # a form POST; the exact same-origin guard then fails.
                    assert r.getheader("Referrer-Policy") == "same-origin"
                cookie = r.getheader("Set-Cookie")
                if cookie:
                    assert "HttpOnly" in cookie and "SameSite=Lax" in cookie, cookie
                    if origin == secure_origin:
                        assert "; Secure" in cookie
                    self.cookie = cookie.split(";", 1)[0]
                return r.status, body
            finally:
                c.close()

    def csrf(page):
        return re.search(r"name='csrf' value='([a-zA-Z0-9_-]+)'", page)[1]

    def verify_credentials_error(page, action, username_html, password, message):
        assert f"<form method='post' action='/{action}'" in page
        assert "role='alert' id='credentials-error'" in page and message in page
        assert f"name='username' autocomplete='username' maxlength='32' value='{username_html}'" in page
        assert password not in page
        password_tag = re.search(r"<input[^>]+type='password'[^>]*>", page)[0]
        assert " value=" not in password_tag

    def exercise():
        anon, alice, bob, admin = (Client() for _ in range(4))
        anon.call("/my", 303)
        anon.call("/login", 200)
        password = "Fixture pass 42!"
        invalid_password = "never-echo-42!"
        escaped_username = "&lt;x&gt;&amp;&#39;"
        rejected = anon.call("/register", 400, {"username": "<x>&'", "password": invalid_password})
        verify_credentials_error(rejected, "register", escaped_username, invalid_password, "3 a 32")
        rejected = anon.call("/login", 401, {"username": names[0], "password": invalid_password})
        verify_credentials_error(rejected, "login", names[0], invalid_password, "Usuário ou senha inválidos.")
        for username in names:
            anon.call("/register", 303, dict(username=username, password=password))
        promote_admin(names[2])
        assert sql(f"SELECT role FROM users WHERE username='{names[2]}'") == "admin"
        promote_admin(names[2])  # idempotent
        assert promote_admin(prefix + "missing", check=False).returncode != 0
        if WEB_DB != WRITER:
            denied = promote_admin(names[0], check=False, database=WEB_DB)
            assert denied.returncode != 0 and "permission denied" in denied.stderr
        assert sql(f"SELECT role FROM users WHERE username='{names[0]}'") == "member"
        blocked = anon.call("/login", 403, dict(username=names[0], password=password), own_origin=False)
        assert "Abrir formulário no endereço correto" in blocked
        assert f"href='{origin}/login'" in blocked
        assert names[0] not in blocked and password not in blocked
        for browser, username in zip((alice, bob, admin), names):
            browser.call("/login", 303, dict(username=username, password=password))
        assert names[0] in alice.call("/my", 200)
        acsrf = csrf(alice.call("/my/new", 200))
        bcsrf = csrf(bob.call("/my/new", 200))
        config = dict(name="Private " + prefix, url=target + "personal", status="200", interval="60", enabled="on")
        alice.call("/my/new", 403, {**config, "csrf": "bad"})
        blocked_create = alice.call("/my/new", 400, {**config, "csrf": acsrf, "url": "https://127.0.0.1/"})
        assert "service-create-error" in blocked_create and "name='url' value=''" in blocked_create
        assert "https://127.0.0.1/" not in blocked_create
        assert config["name"] in blocked_create
        draft_token = "fixture-draft-token"
        attempted_body = '{"draft":"<script>"}'
        invalid_create = alice.call("/my/new", 400, {
            **config, "csrf": acsrf, "status": "not-a-code", "interval": "45",
            "request_method": "POST", "request_payload": attempted_body,
            "request_content_type": "application/json", "expected_body": "draft response",
            "bearer_token": draft_token, "confirm_post": "on"})
        assert "<h1>Novo serviço privado</h1>" in invalid_create and "service-create-error" in invalid_create
        assert "name='status' value='not-a-code'" in invalid_create and "name='interval' value='45'" in invalid_create
        assert "value='POST' selected" in invalid_create and "value='application/json' selected" in invalid_create
        assert "&lt;script&gt;" in invalid_create and "draft response" in invalid_create
        assert draft_token not in invalid_create and "<script>\"}" not in invalid_create
        assert "checked" not in re.search(r"<input[^>]+name='confirm_post'[^>]*>", invalid_create)[0]
        assert " value=" not in re.search(r"<input[^>]+name='bearer_token'[^>]*>", invalid_create)[0]
        assert "0" == sql(f"SELECT count(*) FROM services WHERE name='Private {prefix}'")
        redacted = alice.call("/my/new", 400, {
            **config, "csrf": acsrf, "status": "bad", "request_method": "POST",
            "request_payload": draft_token, "bearer_token": draft_token,
            "confirm_post": "on"})
        assert draft_token not in redacted
        alice.call("/my/new", 303, {**config, "csrf": acsrf})
        private_id = sql(f"SELECT id FROM services WHERE name='Private {prefix}';")
        private = "/my/" + private_id
        editor = alice.call(private, 200)
        assert config["url"] in editor and "aria-haspopup='dialog'" in editor
        assert "<dialog" in editor and "data-edit-fallback" in editor
        invalid_edit = alice.call(private, 400, {**config, "csrf": acsrf, "interval": "invalid"})
        assert "open data-edit-error" in invalid_edit and "service-edit-error" in invalid_edit
        assert "name='interval' value='invalid'" in invalid_edit
        assert "Os dados anteriores continuam em uso" in invalid_edit
        assert "60" == sql(f"SELECT interval_seconds FROM services WHERE id='{private_id}'")
        invalid_host = alice.call(private, 400, {**config, "csrf": acsrf, "url": "https://127.0.0.1/"})
        assert "open data-edit-error" in invalid_host and "https://127.0.0.1/" not in invalid_host
        assert config["url"] in invalid_host and "name='url' value=''" in invalid_host
        alice.call(private, 303, {**config, "csrf": acsrf, "interval": "90"}, location=private)
        assert "name='interval' value='90'" in alice.call(private, 200)
        custom = {**config, "csrf": acsrf, "interval": "90", "enabled": "",
                  "request_method": "POST", "request_payload": '{"fixture":"<script>"}',
                  "request_content_type": "application/json", "expected_body": "fixture-ok"}
        missing_confirmation = alice.call(private, 400, custom)
        assert "Confirme que o POST" in missing_confirmation
        assert "value='POST' selected" in missing_confirmation and "fixture-ok" in missing_confirmation
        assert "checked" not in re.search(r"<input[^>]+name='enabled'[^>]*>", missing_confirmation)[0]
        assert "checked" not in re.search(r"<input[^>]+name='confirm_post'[^>]*>", missing_confirmation)[0]
        alice.call(private, 303, {**custom, "confirm_post": "on"}, location=private)
        editor = alice.call(private, 200)
        assert "fixture-ok" in editor and "&lt;script&gt;" in editor
        assert "<script>\"}" not in editor
        assert "POST" == sql(f"SELECT request_method FROM services WHERE id='{private_id}';")
        assert "fixture-ok" not in bob.call("/my", 200)
        alice.call(private, 303, {**custom, "request_payload": "é" * 4000, "confirm_post": "on"}, location=private)
        assert "8000" == sql(f"SELECT octet_length(request_payload) FROM services WHERE id='{private_id}';")
        alice.call(private, 400, {**custom, "request_method": "HEAD", "confirm_post": "on"})

        # Preserve the legacy default, then exercise structural JSON monitoring.
        assert "contains" == sql(f"SELECT expected_body_mode FROM services WHERE id='{private_id}';")
        json_config = {**config, "csrf": acsrf, "request_method": "GET",
                       "expected_body_mode": "json_fields",
                       "expected_body": '{"status":"ok","database":{"connected":true},"fixture":"<script>"}'}
        for invalid in ("", "{", "[]", "true", "null"):
            alice.call(private, 400, {**json_config, "expected_body": invalid})
        alice.call(private, 400, {**json_config, "expected_body_mode": "unknown"})
        alice.call(private, 400, {**json_config, "request_method": "HEAD"})
        alice.call(private, 303, json_config, location=private)
        editor = alice.call(private, 200)
        assert "name='expected_body_mode'" in editor
        assert "value='json_fields' selected" in editor
        assert "&lt;script&gt;" in editor and '<script>\"}' not in editor
        assert "json_fields" == sql(f"SELECT expected_body_mode FROM services WHERE id='{private_id}';")
        bob.call(private, 404)
        bob.call(private, 404, {**json_config, "csrf": bcsrf})

        sql(f"""
            INSERT INTO service_checks (service_id,checked_at,status,http_status,latency_ms,error_reason) VALUES
            ('{private_id}',now()-interval '15 seconds','down',200,55,'json_mismatch'),
            ('{private_id}',now()-interval '45 seconds','down',200,42,'invalid_json'),
            ('{private_id}',now()-interval '75 seconds','down',200,68,'body_unavailable');
        """)
        dashboard = alice.call("/my", 200)
        assert "Campos JSON diferentes do esperado" in dashboard and "55 ms" in dashboard
        detail = alice.call(private, 200)
        for reason in ("Campos JSON diferentes do esperado", "Resposta não contém JSON válido",
                       "Corpo da resposta indisponível para validação"):
            assert reason in detail
        assert "Campos JSON diferentes do esperado" not in bob.call("/my", 200)

        # Only synthetic credentials are used; they must never be echoed or
        # stored in clear text, and edits must not silently retarget a token.
        probe_token = "fixture-token-A"
        malformed_token = "fixture-token-A\r\nX-Fake: injected"
        invalid = alice.call(private, 400, {**json_config, "bearer_token": malformed_token})
        assert "fixture-token-A" not in invalid and "X-Fake" not in invalid
        alice.call(private, 303, {**json_config, "bearer_token": probe_token}, location=private)
        cipher = sql(f"SELECT bearer_token_ciphertext FROM services WHERE id='{private_id}';")
        assert cipher.startswith("v1:") and probe_token not in cipher
        editor = alice.call(private, 200)
        assert "Token configurado" in editor
        token_input = re.search(r"<input[^>]+name='bearer_token'[^>]*>", editor)[0]
        assert "type='password'" in token_input and " value=" not in token_input
        assert probe_token not in editor and cipher not in editor
        alice.call(private, 303, json_config, location=private)
        assert cipher == sql(f"SELECT bearer_token_ciphertext FROM services WHERE id='{private_id}';")
        changed_target = {**json_config, "url": target + "changed"}
        denied = alice.call(private, 400, changed_target)
        assert "remova ou substitua" in denied
        assert f"name='url' value='{changed_target['url']}'" in denied
        assert "Os dados anteriores continuam em uso" in denied
        assert cipher == sql(f"SELECT bearer_token_ciphertext FROM services WHERE id='{private_id}';")
        assert probe_token not in denied and cipher not in denied
        bob.call(private, 404, {**json_config, "csrf": bcsrf, "bearer_token": "fixture-unauthorized"})
        assert cipher == sql(f"SELECT bearer_token_ciphertext FROM services WHERE id='{private_id}';")
        alice.call(private, 303, {**changed_target, "bearer_token": "fixture-token-B"}, location=private)
        rotated = sql(f"SELECT bearer_token_ciphertext FROM services WHERE id='{private_id}';")
        assert rotated.startswith("v1:") and rotated != cipher
        alice.call(private, 400, {**changed_target, "bearer_token": "fixture-token-C", "remove_bearer_token": "on"})
        alice.call(private, 303, {**json_config, "remove_bearer_token": "on"}, location=private)
        assert "t" == sql(f"SELECT bearer_token_ciphertext IS NULL FROM services WHERE id='{private_id}';")
        # Combined percent-encoded limits are accepted without revealing tokens.
        max_config = {**custom, "request_payload": "é" * 4000, "expected_body": "?" * 1024,
                      "bearer_token": "+" * 4096, "confirm_post": "on"}
        alice.call(private, 303, max_config, location=private)
        editor = alice.call(private, 200)
        assert "+" * 4096 not in editor and "Token configurado" in editor
        assert "8000|1024|5503" == sql(
            f"SELECT octet_length(request_payload),octet_length(expected_body),octet_length(bearer_token_ciphertext) FROM services WHERE id='{private_id}';")
        alice.call(private, 303, {**json_config, "remove_bearer_token": "on"}, location=private)

        bob.call(private, 404)
        bob.call(private, 404, {**config, "csrf": bcsrf})
        anon.call("/api/v1/services/" + private_id, 404)
        anon.call("/community/" + private_id, 404)
        bob.call("/admin", 403)

        admin_csrf = csrf(admin.call("/admin", 200))
        public_config = dict(name=label, url=target, status="200", interval="60", csrf=admin_csrf)
        admin.call("/admin/publish", 400, {**public_config, "bearer_token": "fixture-public-token"})
        # Reaching installation capacity is an actionable conflict, not a server failure.
        cap_label = "capacity fixture " + prefix
        sql(f"""
            INSERT INTO services(id,name,url,expected_status,interval_seconds,enabled,visibility)
            SELECT gen_random_uuid(),'{cap_label}','https://example.invalid/capacity',200,60,true,'private'
            FROM generate_series(1, GREATEST(0, 64-(SELECT count(*)::int FROM services WHERE enabled)));
        """)
        try:
            exhausted = alice.call("/my/new", 409, {**config, "name": "Extra monitored service", "csrf": acsrf})
            assert "Limite de 64 serviços ativos" in exhausted and "Extra monitored service" in exhausted
            exhausted_admin = admin.call("/admin/publish", 409, public_config)
            assert "Limite de 64 serviços ativos" in exhausted_admin
        finally:
            sql(f"DELETE FROM services WHERE name='{cap_label}';")
        admin.call("/admin/publish", 303, public_config)
        admin.call("/admin/publish", 409, public_config)
        public_id = sql(f"SELECT id FROM services WHERE name='{label}';")
        assert sql(f"SELECT managed FROM services WHERE id='{public_id}';") == "t"
        assert sql(f"SELECT managed FROM services WHERE id='{private_id}';") == "t"
        community = "/community/" + public_id
        details = "/api/v1/services/" + public_id
        assert target not in anon.call(details, 200)
        assert "health" in anon.call(details, 200)
        alice.call(community + "/favorite", 303, {"csrf": acsrf})
        favorite_label = "favorite fixture " + prefix
        sql(f"""
            INSERT INTO services(id,name,url,expected_status,interval_seconds,enabled,visibility)
            SELECT gen_random_uuid(),'{favorite_label}','https://example.invalid/favorite',200,60,false,'community'
            FROM generate_series(1,100);
        """)
        try:
            sql(f"""
                INSERT INTO service_favorites(user_id,service_id)
                SELECT u.id,s.id FROM users u,services s WHERE u.username='{names[0]}' AND s.name='{favorite_label}'
                ORDER BY s.id LIMIT 99;
            """)
            target_id = sql(f"SELECT s.id FROM services s WHERE s.name='{favorite_label}' AND NOT EXISTS(SELECT 1 FROM service_favorites f WHERE f.service_id=s.id) LIMIT 1")
            capped = alice.call(f"/community/{target_id}/favorite", 409, {"csrf": acsrf})
            assert "Limite de 100 favoritos" in capped
        finally:
            sql(f"DELETE FROM service_favorites WHERE service_id IN (SELECT id FROM services WHERE name='{favorite_label}'); DELETE FROM services WHERE name='{favorite_label}';")
        alice.call(community + "/comment", 303, {"csrf": acsrf, "body": "<script>text</script>"})
        alice.call(community + "/report", 303, {"csrf": acsrf})
        alice.call(community + "/report", 429, {"csrf": acsrf})
        thread = anon.call(community, 200)
        assert "&lt;script&gt;text&lt;/script&gt;" in thread and "<script>text</script>" not in thread
        assert "1 nas últimas 24h" in re.sub(r"<[^>]+>", "", thread)

        sql(f"""
            INSERT INTO service_checks (service_id,checked_at,status,http_status,latency_ms) VALUES
            ('{public_id}',now()-interval '3 minutes','up',200,50),
            ('{public_id}',now()-interval '2 minutes','down',503,60),
            ('{public_id}',now()-interval '1 minute','up',200,40);
        """)
        alice_page = alice.call("/my", 200)
        assert "ficou indisponível" in alice_page and "voltou a responder" in alice_page
        assert "ficou indisponível" not in bob.call("/my", 200)
        alert_id = re.search(r"action='/my/alerts/(\d+)'", alice_page)[1]
        bob.call("/my/alerts/" + alert_id, 404, {"csrf": bcsrf})
        alice.call("/my/alerts/" + alert_id, 303, {"csrf": acsrf})
        follow_page = alice.call("/my", 200)
        assert f"action='/my/alerts/{alert_id}'" not in follow_page

        admin_page = admin.call("/admin", 200)
        comment_id = re.search(r"action='/admin/hide/comment/([a-f0-9-]+)'", admin_page)[1]
        report_id = re.search(r"action='/admin/hide/report/([a-f0-9-]+)'", admin_page)[1]
        bob.call("/admin/hide/comment/" + comment_id, 403, {"csrf": bcsrf})
        admin.call("/admin/hide/comment/" + comment_id, 303, {"csrf": admin_csrf})
        admin.call("/admin/hide/report/" + report_id, 303, {"csrf": admin_csrf})
        visible = anon.call(community, 200)
        assert "&lt;script&gt;text&lt;/script&gt;" not in visible
        assert "0 nas últimas 24h" in re.sub(r"<[^>]+>", "", visible)
        assert sql(f"SELECT count(*) FROM service_checks WHERE service_id='{public_id}';") == "3"
        admin.call("/admin/services/" + public_id + "/disable", 303, {"csrf": admin_csrf})
        admin.call("/admin/services/" + public_id + "/archive", 303, {"csrf": admin_csrf})
        anon.call(details, 404)
        anon.call(community, 404)
        assert label not in alice.call("/my", 200)
        old_cookie = alice.cookie
        alice.call("/logout", 303, {"csrf": acsrf})
        alice.cookie = old_cookie
        alice.call("/my", 303)

    def clean():
        users = ", ".join(f"'{name}'" for name in names)
        labels = f"'Private {prefix}', '{label}'"
        sql(f"""
          DELETE FROM community_comments WHERE service_id IN (SELECT id FROM services WHERE name IN ({labels}));
          DELETE FROM community_failure_reports WHERE service_id IN (SELECT id FROM services WHERE name IN ({labels}));
          DELETE FROM service_checks WHERE service_id IN (SELECT id FROM services WHERE name IN ({labels}));
          DELETE FROM services WHERE name IN ({labels});
          DELETE FROM users WHERE username IN ({users});
          DELETE FROM registration_invites WHERE username IN ({users});
        """)

    @contextmanager
    def app(status="", social="false", invite_only=False, registration=True, post=False, token_key="", legacy=False, secure=None):
        nonlocal origin
        origin = secure_origin if (invite_only if secure is None else secure) else local_origin
        with tempfile.TemporaryFile(mode="w+") as log:
            worker = subprocess.Popen(
                ["gleam", "run", "-m", "pulsebeam/web_app"],
                env={**os.environ, "PULSEBEAM_WEB_BIND": "127.0.0.1",
                     "PULSEBEAM_WEB_PORT": str(port), "PULSEBEAM_WEB_ORIGIN": origin,
                     "PULSEBEAM_WEB_DATABASE_URL": WEB_DB,
                     "PULSEBEAM_HOSTED_ORIGIN": secure_origin if legacy else "",
                     "PULSEBEAM_REGISTRATION_OPEN": str(registration).lower(),
                     "PULSEBEAM_INVITE_ONLY": str(invite_only).lower(), "PULSEBEAM_MANAGED_HOSTS": host,
                     "PULSEBEAM_STATUS_ENABLED": status, "PULSEBEAM_STATUS_SOCIAL_ENABLED": social,
                     "PULSEBEAM_POST_HOSTS": host if post else "", "PULSEBEAM_TOKEN_KEY": token_key},
                stdout=log, stderr=log, start_new_session=True,
            )
            try:
                if legacy or (invite_only and origin == local_origin):
                    assert worker.wait(timeout=35) != 0
                    log.seek(0)
                    assert ("Perfil antigo removido" if legacy else "HTTP loopback") in log.read()
                    yield
                    return
                deadline = time.monotonic() + 35
                while time.monotonic() < deadline and worker.poll() is None:
                    try:
                        Client().call("/healthz", 200)
                        break
                    except OSError:
                        time.sleep(.2)
                else:
                    raise AssertionError("Platform did not start")
                yield
            except Exception:
                log.seek(0)
                print(log.read())
                raise
            finally:
                if worker.poll() is None:
                    os.killpg(worker.pid, signal.SIGTERM)
                worker.wait(timeout=8)


    def promote_admin(username, check=True, database=WRITER):
        return subprocess.run(
            ["psql", "--dbname", database, "-XAtq", "-v", "ON_ERROR_STOP=1",
             "-v", f"username={username}", "-f", "scripts/promote_admin.sql"],
            text=True, capture_output=True, timeout=12, check=check,
        )

    def issue_invite(username):
        return subprocess.check_output(
            ["psql", "--dbname", WRITER, "-XAtq", "-v", "ON_ERROR_STOP=1",
             "-v", f"username={username}", "-f", "scripts/issue_invite.sql"],
            text=True, timeout=12,
        ).strip()

    def invite_exercise():
        anon = Client()
        assert label in anon.call("/", 200)
        assert label in anon.call("/api/v1/services", 200)
        anon.call("/my", 303, location="/login")
        assert "Criar conta com convite" in anon.call("/login", 200)
        assert "Código do convite" in anon.call("/register", 200)
        password = "Fixture pass 42!"
        first_code = issue_invite(names[0])
        code = issue_invite(names[0])
        expired = issue_invite(names[1])
        assert re.fullmatch(r"[a-f0-9]{64}", code) and code != first_code
        sql(f"UPDATE registration_invites SET expires_at=now() WHERE username='{names[1]}';")
        for name, invite in ((names[0], ""), (names[0], first_code),
                             (names[1], code), (names[1], expired)):
            rejected = anon.call("/register", 400, dict(username=name, password=password, invite=invite))
            verify_credentials_error(rejected, "register", name, password, "Convite inválido")
            if invite:
                assert invite not in rejected
        form = dict(username=names[0], password=password, invite=code)
        anon.call("/register", 403, form, own_origin=False)
        invalid = anon.call("/register", 400, {**form, "password": "short"})
        assert "3 a 32" in invalid and code not in invalid
        with ThreadPoolExecutor(max_workers=2) as pool:
            def redeem(_):
                return Client().exchange("/register", (303, 400), form)[0]
            assert sorted(pool.map(redeem, range(2))) == [303, 400]
        anon.call("/register", 400, form)
        assert sql(f"SELECT role FROM users WHERE username='{names[0]}'") == "member"
        anon.call("/login", 303, dict(username=names[0], password=password), location="/my")
        assert names[0] in anon.call("/my", 200)
        token = csrf(anon.call("/my/new", 200))
        config = dict(name="Private " + prefix, url="https://unapproved.example.invalid/",
                      status="200", interval="60", enabled="on", csrf=token)
        anon.call("/my/new", 400, config)
        post = {**config, "url": target, "request_method": "POST", "confirm_post": "on", "request_payload": "{}"}
        anon.call("/my/new", 400, post)
        anon.call("/my/new", 303, {**config, "url": target})
        private_id = sql(f"SELECT id FROM services WHERE name='Private {prefix}'")
        anon.call(f"/my/{private_id}", 400, post)
        denied = anon.call(f"/my/{private_id}", 400, {**config, "url": target, "bearer_token": "fixture-keyless"})
        assert "Chave de criptografia indisponível" in denied and "fixture-keyless" not in denied
        Client().call(f"/status/{private_id}", 404)
        Client().call(f"/api/v1/services/{private_id}", 404)
        anon.call("/admin", 403)

    pub = str(uuid4())
    old_default = sql("SELECT was_published FROM status_upgrade_default")
    assert old_default in ("t", "f")
    public_paths = (
        "/status", f"/status/{pub}", "/services", f"/services/{pub}",
        "/api/v1/services", f"/api/v1/services/{pub}", f"/community/{pub}", f"/status/{pub}/incidents", "/admin",
    )
    try:
        sql(f"""
          INSERT INTO services (id,name,url,expected_status,interval_seconds,visibility)
          VALUES ('{pub}','{label}', 'https://{host}/status-modes',200,60,'community');
          UPDATE status_upgrade_default SET was_published=false;
        """)
        with app(status="false", registration=False):
            anon = Client()
            anon.call("/register", 404)
            anon.call("/register", 404, {"username": names[0], "password": "Fixture pass 42!"})
        # A removed profile marker must not allow implicit/open enrollment.
        with app(status="false", registration=True, legacy=True):
            pass
        # Invitations require HTTPS even on loopback.
        with app(status="false", registration=True, invite_only=True, secure=False):
            pass
        # Invite enrollment is independent of the optional shared Status surface.
        with app(status="false", invite_only=True, registration=False):
            anon = Client()
            assert "Código do convite" in anon.call("/register", 200)
            anon.call("/status", 404)
            anon.call("/api/v1/services", 404)
        # Both flags intentionally enabled: invite-only must take precedence.
        with app(status="true", invite_only=True):
            invite_exercise()
        sql(f"DELETE FROM services WHERE name='Private {prefix}';")
        sql(f"DELETE FROM users WHERE username='{names[0]}';")
        with app(social="true"):
            anon = Client()
            anon.call("/", 303, location="/login")
            assert "href='/status'" not in anon.call("/login", 200)
            for path in public_paths:
                assert label not in anon.call(path, 404)
            anon.call(f"/community/{pub}/comment", 404, {"body": "hidden"})
            anon.call("/admin/publish", 404, {})
            anon.call("/register", 303, {"username": names[0], "password": "Fixture pass 42!"})
            anon.call("/login", 303, {"username": names[0], "password": "Fixture pass 42!"})
            anon.call("/", 303, location="/my")
            dashboard = anon.call("/my", 200)
            assert "Serviços privados" in dashboard and "Favoritos" not in dashboard
            assert label not in dashboard

        with app(status="true"):
            anon = Client()
            assert label in anon.call("/status", 200)
            assert label in anon.call("/services", 200)
            assert label in anon.call(f"/api/v1/services/{pub}", 200)
            assert label in anon.call(f"/status/{pub}", 200)
            assert label in anon.call(f"/services/{pub}", 200)
            thread = anon.call(f"/status/{pub}/incidents", 200)
            assert anon.call(f"/community/{pub}", 200) == thread
            assert "Acompanhar serviço" in thread
            assert "Comentários" not in thread and "Relatos da comunidade" not in thread
            anon.call(f"/community/{pub}/comment", 404, {"body": "disabled"})
            anon.call(f"/status/{pub}/incidents/report", 404, {})
            anon.call("/login", 303, {"username": names[0], "password": "Fixture pass 42!"})
            token = csrf(anon.call(f"/community/{pub}", 200))
            anon.call(f"/status/{pub}/incidents/favorite", 303, {"csrf": token})
            assert label in anon.call("/my", 200)

        sql("UPDATE status_upgrade_default SET was_published=true")
        with app():
            assert label in Client().call(f"/services/{pub}", 200)
            assert label in Client().call("/status", 200)
        with app(status="false"):
            for path in public_paths:
                Client().call(path, 404)

        clean()
        with app(status="true", social="true", post=True, token_key="01" * 32):
            exercise()
        print("Platform HTTP smoke: private default, optional private-instance invites, Status opt-in, legacy links, explicit override, social opt-in, authentication, ownership, incidents and moderation passed.")
    finally:
        sql(f"UPDATE status_upgrade_default SET was_published = {'true' if old_default == 't' else 'false'}")
        clean()


if __name__ == "__main__":
    main()
