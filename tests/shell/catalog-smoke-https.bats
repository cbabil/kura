#!/usr/bin/env bats
# tests/shell/catalog-smoke-https.bats — scripts/catalog-smoke-https.sh: an
# app with an HTTPS port (ADR-045) is asked there too, by a client that
# trusts only the device's own certificate. ssh and curl are stubbed.

REPO_ROOT="${BATS_TEST_DIRNAME}/../.."

setup() {
    load test_helper
    load smoke_setup
    smoke_setup
}

@test "smoke https: an app with an HTTPS port is asked there, by name, trusting only Kura's certificate" {
    TLS=30443
    run smoke_app jellyfin
    [ "$status" -eq 0 ]
    run cat "${CALLS}"
    output_has "https://10.0.0.9/ca.crt"
    output_has "--cacert ${BATS_TEST_TMPDIR}/ca.crt --connect-to kura-nuc.local:30443:10.0.0.9:30443"
    output_has "https://kura-nuc.local:30443/"
}

@test "smoke https: an app without one is not asked over HTTPS" {
    run smoke_app jellyfin
    [ "$status" -eq 0 ]
    run grep -c "https://" "${CALLS}"
    [ "$output" -eq 0 ]
}

@test "smoke https: a page that does not answer over HTTPS fails, and the app is still removed" {
    TLS=30443
    HTTPS=502
    run smoke_app jellyfin
    [ "$status" -ne 0 ]
    output_has "FAILED  jellyfin: its page did not answer over HTTPS"
    run cat "${CALLS}"
    output_has "kura-apps remove jellyfin data"
}

@test "smoke https: a device whose name is not a plain one is not asked" {
    TLS=30443
    NAMED='x; rm -rf /'
    run smoke_app jellyfin
    [ "$status" -ne 0 ]
    run grep -c "https://.*:30443" "${CALLS}"
    [ "$output" -eq 0 ]
}

@test "smoke https: the proxy's command goes with the script; SMOKE_HTTPS=all marks every template" {
    local stage="${BATS_TEST_TMPDIR}/stage"
    stage_files "${stage}"
    [ -x "${stage}/kura-proxy-conf" ] && [ -f "${stage}/kura-proxy.conf" ]
    # without it the templates go as they are
    cmp "${CATALOG}/paperless-ngx/app.json" "${stage}/catalog/paperless-ngx/app.json"
    local before
    before="$(cat "${CATALOG}"/*/app.json | cksum)"
    rm -rf "${stage}"
    SMOKE_HTTPS=all stage_files "${stage}"
    for facts in "${stage}"/catalog/*/app.json; do
        [ "$(jq -r '.https' "${facts}")" = "true" ]
    done
    # the repo's own templates are not touched
    [ "$(cat "${CATALOG}"/*/app.json | cksum)" = "${before}" ]
}

@test "smoke https: an app for HTTPS only is asked over HTTPS, never on its own port" {
    TLS=30443
    run smoke_app vaultwarden
    [ "$status" -eq 0 ]
    run grep -c "http://10.0.0.9:" "${CALLS}"
    [ "$output" -eq 0 ]
    run grep -c "https://kura-nuc.local:30443/" "${CALLS}"
    [ "$output" -ge 2 ]
}

@test "smoke https: an app for HTTPS only that got no HTTPS port fails" {
    run smoke_app vaultwarden
    [ "$status" -ne 0 ]
    output_has "FAILED  vaultwarden"
}
