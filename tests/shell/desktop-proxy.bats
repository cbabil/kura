#!/usr/bin/env bats
# tests/shell/desktop-proxy.bats — HTTPS for apps (ADR-045):
# packages/os-desktop/src/os-proxy-conf, the root command that writes the
# proxy's configuration from the apps installed, and proxy.conf, the part
# of it that never changes. nginx and systemctl are stand-ins here; the
# real nginx is asked in tests/boot.

setup() {
    load test_helper
    ROOT="${BATS_TEST_TMPDIR}/root"
    CALLS="${BATS_TEST_TMPDIR}/calls"
    STATE="${ROOT}/var/lib/kura/proxy"
    CONF="${STATE}/nginx.conf"
    FIXED="${BATS_TEST_DIRNAME}/../../packages/os-desktop/src/proxy.conf"
    mkdir -p "${ROOT}/usr/lib/kura" "${ROOT}/srv/apps" "${STATE}"
    sed 's|__BRAND__|kura|g' "${FIXED}" > "${ROOT}/usr/lib/kura/kura-proxy.conf"
    echo cert > "${STATE}/tls.crt"
    echo key > "${STATE}/tls.key"
    : > "${CALLS}"
    local tmp="${ROOT}/usr/lib/kura/kura-proxy-conf"
    sed -e 's|__BRAND__|kura|g' -e '/^set -euo pipefail$/d' -e '/^main "\$@"$/d' \
        "${BATS_TEST_DIRNAME}/../../packages/os-desktop/src/os-proxy-conf" > "${tmp}"
    # shellcheck disable=SC1090
    PROXY_ROOT="${ROOT}" source "${tmp}"
    NGINX_FAILS=""
    nginx() { echo "nginx $*" >> "${CALLS}"; [ -z "${NGINX_FAILS}" ]; }
    systemctl() { echo "systemctl $*" >> "${CALLS}"; }
}

# app <id> <port> [tls port]: an installed app, as kura-apps leaves it
app() {
    mkdir -p "${ROOT}/srv/apps/$1"
    { echo "KURA_PORT=$2"; [ -z "${3:-}" ] || echo "KURA_TLS_PORT=$3"; } > "${ROOT}/srv/apps/$1/.env"
}

@test "proxy: with no app that has HTTPS there is no configuration and the proxy is stopped" {
    app jellyfin 8096
    echo "old" > "${CONF}"
    run main
    [ "$status" -eq 0 ]
    [ ! -e "${CONF}" ]
    file_has "${CALLS}" "systemctl stop kura-proxy.service"
    run grep -c "^nginx" "${CALLS}"
    [ "$output" = "0" ]
}

@test "proxy: one app: its HTTPS port, sent on to its own port on this device" {
    app jellyfin 8096 30443
    run main
    [ "$status" -eq 0 ]
    file_has "${CONF}" "listen 30443 ssl;"
    file_has "${CONF}" "proxy_pass http://127.0.0.1:8096;"
    # The fixed part first, and the http block it opens is closed
    [ "$(head -n 1 "${CONF}")" = "$(head -n 1 "${ROOT}/usr/lib/kura/kura-proxy.conf")" ]
    [ "$(tail -n 1 "${CONF}")" = "}" ]
    [ "$(file_mode "${CONF}")" = "600" ]
    file_has "${CALLS}" "nginx -t -q -c ${CONF}.new"
    file_has "${CALLS}" "systemctl reload-or-restart kura-proxy.service"
    [ ! -e "${CONF}.new" ]
}

@test "proxy: several apps, each its own server" {
    app jellyfin 8096 30443
    app navidrome 4533 30444
    app memos 5230
    run main
    [ "$status" -eq 0 ]
    [ "$(grep -c "listen .* ssl;" "${CONF}")" -eq 2 ]
    file_has "${CONF}" "proxy_pass http://127.0.0.1:4533;"
    run grep -F "5230" "${CONF}"
    [ "$status" -ne 0 ]
}

@test "proxy: an app whose values are not what Kura writes is left out" {
    app jellyfin 8096 30443
    app navidrome "4533; evil" 30444
    app memos 5230 "30445 ssl; root /"
    app gitea 3000 443
    app vikunja 80 30446
    app "Bad_Name" 3001 30447
    run main
    [ "$status" -eq 0 ]
    [ "$(grep -c "listen .* ssl;" "${CONF}")" -eq 1 ]
    run grep -E "evil|root /|3000|3001|30446" "${CONF}"
    [ "$status" -ne 0 ]
}

@test "proxy: two apps naming one port: only the first has it" {
    app jellyfin 8096 30443
    app navidrome 4533 30443
    run main
    [ "$status" -eq 0 ]
    [ "$(grep -c "listen 30443 ssl;" "${CONF}")" -eq 1 ]
    file_has "${CONF}" "proxy_pass http://127.0.0.1:8096;"
}

@test "proxy: a configuration nginx refuses is not put in place, and the one before does not stay" {
    app jellyfin 8096 30443
    echo "names apps as they were" > "${CONF}"
    NGINX_FAILS=yes
    run main
    [ "$status" -ne 0 ]
    output_has "nginx refused"
    [ ! -e "${CONF}" ] && [ ! -e "${CONF}.new" ]
    [ "$(grep "^systemctl" "${CALLS}")" = "systemctl stop kura-proxy.service" ]
}

@test "proxy: without its certificate it says so and changes nothing" {
    app jellyfin 8096 30443
    rm "${STATE}/tls.crt"
    run main
    [ "$status" -ne 0 ]
    output_has "no certificate"
    [ ! -e "${CONF}" ]
    file_has "${CALLS}" "systemctl stop kura-proxy.service"
}

@test "proxy: the last app gone, the configuration goes and the proxy stops" {
    app jellyfin 8096 30443
    main
    rm -rf "${ROOT}/srv/apps/jellyfin"
    run main
    [ "$status" -eq 0 ]
    [ ! -e "${CONF}" ]
    [ "$(tail -n 1 "${CALLS}")" = "systemctl stop kura-proxy.service" ]
}

# ---- the part that never changes ----

@test "proxy.conf: the desktop's session never reaches an app, and no app can set it" {
    grep -q '__Host-kura=' "${FIXED}"
    grep -qE '^\s*proxy_set_header Cookie \$kura_cookies;' "${FIXED}"
    grep -qE '^\s*proxy_cookie_flags __Host-kura nosecure;' "${FIXED}"
    grep -qE '^\s*proxy_hide_header Clear-Site-Data;' "${FIXED}"
    # One that is still there after the first pass: no cookie is passed
    grep -qE '^\s*map \$kura_stripped \$kura_cookies \{' "${FIXED}"
}

# strip <Cookie header>: what the two maps of proxy.conf leave of it, by
# their own patterns (perl reads them as nginx's PCRE does)
strip() {
    COOKIE="$1" perl -e '
        my $c = $ENV{COOKIE};
        if ($c =~ /^__Host-kura=[^;]*(?:;\s*)?(?<rest>.*)$/) { $c = $+{rest} }
        elsif ($c =~ /^(?<before>.*);\s*__Host-kura=[^;]*(?<after>.*)$/) { $c = "$+{before}$+{after}" }
        $c = "" if $c =~ /(?:^|;)\s*__Host-kura\s*=/;
        print $c;'
}

@test "proxy.conf: the patterns that take the cookie out, tried" {
    # the test's patterns are the file's
    grep -qF '"~^__Host-kura=[^;]*(?:;\s*)?(?<rest>.*)$" $rest;' "${FIXED}"
    grep -qF '"~^(?<before>.*);\s*__Host-kura=[^;]*(?<after>.*)$" $before$after;' "${FIXED}"
    grep -qF '"~(?:^|;)\s*__Host-kura\s*=" "";' "${FIXED}"
    [ "$(strip '__Host-kura=s')" = "" ]
    [ "$(strip '__Host-kura=s; b=2')" = "b=2" ]
    [ "$(strip 'a=1; __Host-kura=s; b=2')" = "a=1; b=2" ]
    [ "$(strip 'a=1; __Host-kura=s')" = "a=1" ]
    [ "$(strip 'x__Host-kura=1; b=2')" = "x__Host-kura=1; b=2" ]
    [ "$(strip 'a=1; b=2')" = "a=1; b=2" ]
    [ "$(strip '__Host-kura=s; __Host-kura=t')" = "" ]
    [ "$(strip 'a=1; __Host-kura=s; __Host-kura=t; b=2')" = "" ]
}

@test "proxy.conf: an app cannot switch the whole host to HTTPS, and is told how it was reached" {
    grep -qE '^\s*proxy_hide_header Strict-Transport-Security;' "${FIXED}"
    grep -qE '^\s*proxy_set_header Host \$http_host;' "${FIXED}"
    grep -qE '^\s*proxy_set_header X-Forwarded-Proto https;' "${FIXED}"
    # Where the request came from: not told, and not taken from the client
    for header in X-Forwarded-For X-Real-IP Forwarded; do
        grep -qE "^\s*proxy_set_header ${header} \"\";" "${FIXED}"
    done
}

@test "proxy.conf: WebSockets, uploads of any size, long streams" {
    grep -qE '^\s*proxy_set_header Upgrade \$http_upgrade;' "${FIXED}"
    grep -qE '^\s*client_max_body_size 0;' "${FIXED}"
    grep -qE '^\s*proxy_request_buffering off;' "${FIXED}"
    grep -qE '^\s*proxy_read_timeout 1h;' "${FIXED}"
}

@test "proxy.conf: the buffers are as large as the first one, or nginx refuses it" {
    # seen on a device: a 16k proxy_buffer_size beside the default 8 of 4k
    grep -qE '^\s*proxy_buffer_size 16k;' "${FIXED}"
    grep -qE '^\s*proxy_buffers 8 16k;' "${FIXED}"
}

@test "proxy.conf: Kura's certificate, modern TLS only, nothing kept on disk" {
    grep -qE '^\s*ssl_certificate /var/lib/__BRAND__/proxy/tls.crt;' "${FIXED}"
    grep -qE '^\s*ssl_protocols TLSv1.2 TLSv1.3;' "${FIXED}"
    grep -qE '^\s*access_log off;' "${FIXED}"
    grep -qE '^\s*server_tokens off;' "${FIXED}"
}
