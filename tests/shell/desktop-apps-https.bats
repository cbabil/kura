#!/usr/bin/env bats
# tests/shell/desktop-apps-https.bats — HTTPS for apps (ADR-045), the part
# packages/os-desktop/src/os-apps has: the second port an app gets when its
# template says "https", and telling the proxy. The proxy's own command is
# in desktop-proxy.bats.

setup() {
    load test_helper
    load apps_setup
    apps_setup
}

tls_of() { sed -n 's/^KURA_TLS_PORT=//p' "${ROOT}/srv/apps/$1/.env"; }
# https <id>...: these templates say they work behind the proxy
https() {
    local id facts
    for id in "$@"; do
        facts="${ROOT}/usr/lib/kura/catalog/${id}/app.json"
        jq '.https = true' "${facts}" > "${facts}.new" && mv "${facts}.new" "${facts}"
    done
}

@test "https: an app whose template says so gets the first port of the range" {
    https jellyfin
    run main install jellyfin 8096
    [ "$status" -eq 0 ]
    [ "$(tls_of jellyfin)" = "30443" ]
    [ "$(sed -n 's/^KURA_PORT=//p' "${ROOT}/srv/apps/jellyfin/.env")" = "8096" ]
}

@test "https: an app whose template does not say so gets none" {
    run main install jellyfin 8096
    [ "$status" -eq 0 ]
    [ -z "$(tls_of jellyfin)" ]
}

@test "https: two apps never share a port, running or not" {
    https jellyfin navidrome
    main install jellyfin 8096
    run main install navidrome 4533
    [ "$status" -eq 0 ]
    [ "$(tls_of navidrome)" = "30444" ]
}

@test "https: a port something else listens on is passed over" {
    https jellyfin
    BUSY="30443 30444"
    run main install jellyfin 8096
    [ "$status" -eq 0 ]
    [ "$(tls_of jellyfin)" = "30445" ]
}

@test "https: an update keeps the port, though the proxy listens on it" {
    https jellyfin navidrome
    main install navidrome 4533
    main install jellyfin 8096
    BUSY="30443 30444"
    run main update jellyfin
    [ "$status" -eq 0 ]
    [ "$(tls_of jellyfin)" = "30444" ]
}

@test "https: an update gives a port to an app installed before there was one" {
    main install jellyfin 8096
    [ -z "$(tls_of jellyfin)" ]
    https jellyfin
    run main update jellyfin
    [ "$status" -eq 0 ]
    [ "$(tls_of jellyfin)" = "30443" ]
}

@test "https: a port that is not one of the range is not kept" {
    https jellyfin
    main install jellyfin 8096
    sed -i.bak 's/^KURA_TLS_PORT=.*/KURA_TLS_PORT=443/' "${ROOT}/srv/apps/jellyfin/.env"
    run main update jellyfin
    [ "$status" -eq 0 ]
    [ "$(tls_of jellyfin)" = "30443" ]
}

@test "https: with no port left the app is installed all the same, and says so" {
    https jellyfin
    BUSY="$(seq 30443 30542 | tr '\n' ' ')"
    run main install jellyfin 8096
    [ "$status" -eq 0 ]
    [ -z "$(tls_of jellyfin)" ]
    output_has "no HTTPS port is left"
}

@test "https: an app's own port cannot be one of the range" {
    run main install jellyfin 30450
    [ "$status" -ne 0 ]
    output_has "kept for HTTPS"
    [ ! -e "${ROOT}/srv/apps/jellyfin/.env" ]
}

@test "https: the proxy is told after an install, an update and a removal" {
    main install jellyfin 8096
    [ "$(grep -c '^proxy-conf$' "${CALLS}")" -eq 1 ]
    main update jellyfin
    [ "$(grep -c '^proxy-conf$' "${CALLS}")" -eq 2 ]
    main remove jellyfin
    [ "$(grep -c '^proxy-conf$' "${CALLS}")" -eq 3 ]
    # After the app's files are as they will stay: the proxy reads them
    [ "$(tail -n 1 "${CALLS}")" = "proxy-conf" ]
}

@test "https: the proxy is told when an install is taken back" {
    https jellyfin
    FAIL="up --detach"
    run main install jellyfin 8096
    [ "$status" -ne 0 ]
    [ "$(tail -n 1 "${CALLS}")" = "proxy-conf" ]
}

@test "https: the proxy failing does not fail the app, and is told" {
    https jellyfin
    touch "${ROOT}/proxy-fails"
    run main install jellyfin 8096
    [ "$status" -eq 0 ]
    output_has "HTTPS for apps was not set up"
    output_has "Installed jellyfin on port 8096."
    run main update jellyfin
    [ "$status" -eq 0 ]
    run main remove jellyfin
    [ "$status" -eq 0 ]
}
