#!/bin/sh
# CI only: ephemeral self-signed certificate and synthetic loopback app.
set -eu
tmp=$(mktemp -d)
cid=
cleanup() {
    if [ -n "$cid" ]; then docker rm -f "$cid" >/dev/null 2>&1 || :; fi
    rm -rf "$tmp"
}
trap cleanup EXIT HUP INT TERM
mkdir "$tmp/tls"
openssl req -x509 -newkey rsa:2048 -nodes -days 1 \
    -subj /CN=pulsebeam.example.invalid \
    -addext subjectAltName=DNS:pulsebeam.example.invalid \
    -keyout "$tmp/tls/privkey.pem" -out "$tmp/tls/fullchain.pem" >/dev/null 2>&1
sed -e 's/listen 443 ssl;/listen 18443 ssl;/' \
    -e 's@http://127.0.0.1:8080;@http://127.0.0.1:18080;@' \
    docker/nginx.conf.example > "$tmp/default.conf"
cid=$(docker run -d --network host \
    -v "$tmp/tls:/etc/nginx/tls:ro" \
    -v "$tmp/default.conf:/etc/nginx/conf.d/default.conf:ro" \
    nginx:stable-alpine@sha256:83cc137be6094da4a311e2882a048eb15d463ff06250f4c05dd611d27468bdce)
docker exec "$cid" nginx -t

request() {
    curl --noproxy '*' --silent --show-error --max-time 10 \
        --cacert "$tmp/tls/fullchain.pem" \
        --resolve pulsebeam.example.invalid:18443:127.0.0.1 \
        "$@"
}
url=https://pulsebeam.example.invalid:18443
request --fail --retry 5 --retry-all-errors --retry-delay 1 -D "$tmp/headers" "$url/healthz" >/dev/null
grep -qi '^Strict-Transport-Security: max-age=31536000' "$tmp/headers"
# 63KiB is accepted by ingress (app rejects unauthorized form); 65KiB is not.
head -c 64512 /dev/zero | tr '\000' x > "$tmp/allowed"
head -c 66560 /dev/zero | tr '\000' x > "$tmp/denied"
code=$(request --data-binary @"$tmp/allowed" -o /dev/null -w '%{http_code}' "$url/my/new")
case "$code" in 400|401|403|404|303) ;; *) echo "unexpected in-budget form response $code"; exit 1;; esac
code=$(request --data-binary @"$tmp/denied" -o /dev/null -w '%{http_code}' "$url/my/new")
test "$code" = 413
for attempt in 1 2 3 4 5 6 7 8; do
    code=$(request --data x -o /dev/null -w '%{http_code}' "$url/login")
    if [ "$code" = 429 ]; then
        printf 'Verified TLS/HSTS, body budget and POST rate limiting\n'
        exit 0
    fi
done
echo "POST budget did not reject synthetic burst" >&2
exit 1
