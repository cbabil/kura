#!/bin/bash
# tests/boot/proxy-nginx.sh — HTTPS for apps (ADR-045) with the real nginx:
# the proxy's configuration, as kura-proxy-conf writes it, between a client
# and a stand-in app. Proves what the shell tests can only read: the
# desktop's cookie does not reach the app, the app cannot set it or switch
# the host to HTTPS, an upgrade and a large upload pass.
#
# Needs nginx, python3, curl and openssl; changes nothing outside a
# temporary folder and runs without rights. Usage: proxy-nginx.sh

set -euo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
SRC="${REPO}/packages/os-desktop/src"
WORK="$(mktemp -d)"
APP_PORT=18096
TLS_PORT=30449
PIDS=()
BAD=0
trap 'kill "${PIDS[@]}" 2> /dev/null || true; rm -rf "${WORK}"' EXIT

check() {
    local name="$1"
    shift
    if "$@"; then echo "ok      ${name}"; else echo "FAILED  ${name}"; BAD=1; fi
}

for tool in nginx python3 curl openssl; do
    command -v "${tool}" > /dev/null || { echo "proxy-nginx.sh needs ${tool}" >&2; exit 2; }
done

# The stand-in app: answers with the headers it was sent, and tries to set
# the desktop's cookie and HSTS
cat > "${WORK}/app.py" <<'PY'
import http.server, sys
class App(http.server.BaseHTTPRequestHandler):
    def answer(self):
        size = int(self.headers.get("Content-Length") or 0)
        got = 0
        while got < size:
            chunk = self.rfile.read(min(1 << 20, size - got))
            if not chunk:
                break
            got += len(chunk)
        body = ("".join(f"{k}: {v}\n" for k, v in self.headers.items()) + f"body: {got}\n").encode()
        self.send_response(200)
        self.send_header("Strict-Transport-Security", "max-age=31536000")
        self.send_header("Set-Cookie", "__Host-kura=forged; Secure; Path=/")
        self.send_header("Set-Cookie", "app=1; Secure; Path=/")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)
    do_GET = do_POST = answer
    def log_message(self, *a): pass
http.server.HTTPServer(("127.0.0.1", int(sys.argv[1])), App).serve_forever()
PY
python3 "${WORK}/app.py" "${APP_PORT}" &
PIDS+=($!)

# The proxy as on a device, in this folder: the command's own output, with
# the paths a device has moved here and no change of user
mkdir -p "${WORK}/root/usr/lib/kura" "${WORK}/root/srv/apps/demo" "${WORK}/root/var/lib/kura/proxy"
state="${WORK}/root/var/lib/kura/proxy"
sed -e 's|__BRAND__|kura|g' "${SRC}/os-proxy-conf" > "${WORK}/root/usr/lib/kura/kura-proxy-conf"
sed -e 's|__BRAND__|kura|g' -e '/^user /d' -e "s|/run/kura-proxy.pid|${WORK}/nginx.pid|" \
    -e "s|/var/lib/kura/proxy/|${state}/|g" "${SRC}/proxy.conf" > "${WORK}/root/usr/lib/kura/kura-proxy.conf"
# nginx's own folders for what it keeps a moment, which only root has
for kind in client_body proxy fastcgi uwsgi scgi; do
    echo "    ${kind}_temp_path ${WORK}/tmp-${kind};" >> "${WORK}/root/usr/lib/kura/kura-proxy.conf"
done
printf 'KURA_PORT=%s\nKURA_TLS_PORT=%s\n' "${APP_PORT}" "${TLS_PORT}" > "${WORK}/root/srv/apps/demo/.env"
openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 -nodes -days 2 -subj "/CN=localhost" \
    -addext "subjectAltName=DNS:localhost" -keyout "${state}/tls.key" -out "${state}/tls.crt" 2> /dev/null
# systemctl stands in as a function: a device's /tmp runs no files
systemctl() { :; }
export -f systemctl
PROXY_ROOT="${WORK}/root" bash "${WORK}/root/usr/lib/kura/kura-proxy-conf" > /dev/null ||
    { echo "FAILED  nginx refused the configuration"; exit 1; }
nginx -c "${state}/nginx.conf" -p "${WORK}" -e "${WORK}/error.log" -g "daemon off;" &
PIDS+=($!)

ask() { curl --silent --max-time 20 --cacert "${state}/tls.crt" "$@" "https://localhost:${TLS_PORT}/"; }
up=""
for _ in $(seq 1 50); do
    if ask --fail -o /dev/null 2> /dev/null; then up=yes; break; fi
    sleep 0.2
done
[ -n "${up}" ] || { echo "FAILED  the proxy did not answer"; cat "${WORK}/error.log" 2> /dev/null || true; exit 1; }

seen="$(ask -H 'Cookie: a=1; __Host-kura=s3cret; b=2')"
check "the app is reached over HTTPS" grep -q "^X-Forwarded-Proto: https" <<< "${seen}"
check "the desktop's cookie does not reach it" bash -c '! grep -q "s3cret" <<< "$1"' _ "${seen}"
check "sent twice, no cookie reaches it" bash -c '! grep -qi "^Cookie:" <<< "$1"' _ "$(ask -H 'Cookie: a=1; __Host-kura=s3cret; __Host-kura=t')"
check "what the client says about where it is does not" bash -c '! grep -qiE "^(X-Forwarded-For|X-Real-IP|Forwarded):" <<< "$1"' _ "$(ask -H 'X-Forwarded-For: 127.0.0.1' -H 'X-Real-IP: 127.0.0.1' -H 'Forwarded: for=127.0.0.1')"
check "the app's own cookies do" grep -q "^Cookie: a=1; b=2" <<< "${seen}"
check "alone, the desktop's cookie leaves none" bash -c '! grep -qi "^Cookie:" <<< "$1"' _ "$(ask -H 'Cookie: __Host-kura=s3cret')"
check "first of several, it leaves the others" grep -q "^Cookie: b=2" <<< "$(ask -H 'Cookie: __Host-kura=s3cret; b=2')"
check "the host is passed as it was asked" grep -q "^Host: localhost:${TLS_PORT}" <<< "${seen}"
check "no X-Forwarded-For is added" bash -c '! grep -qi "^X-Forwarded-For:" <<< "$1"' _ "${seen}"
headers="$(ask -o /dev/null -D -)"
check "the app cannot switch the host to HTTPS" bash -c '! grep -qi "^strict-transport-security" <<< "$1"' _ "${headers}"
check "the app cannot set the desktop's cookie" bash -c '! grep -i "^set-cookie: __Host-kura" <<< "$1" | grep -qi "secure"' _ "${headers}"
check "its own cookies keep their flags" bash -c 'grep -i "^set-cookie: app=1" <<< "$1" | grep -qi "secure"' _ "${headers}"
check "an upgrade is passed on" grep -qi "^Upgrade: websocket" <<< "$(ask -H 'Connection: Upgrade' -H 'Upgrade: websocket')"
head -c 33554432 /dev/zero > "${WORK}/big"
check "a 32 MiB upload passes" grep -q "^body: 33554432" <<< "$(ask -X POST --data-binary "@${WORK}/big" -H 'Expect:')"
check "plain HTTP on the port is sent to HTTPS" grep -q "^307$" <<< "$(curl --silent --max-time 5 -o /dev/null -w '%{http_code}' "http://localhost:${TLS_PORT}/")"

exit "${BAD}"
