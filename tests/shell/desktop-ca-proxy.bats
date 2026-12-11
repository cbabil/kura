#!/usr/bin/env bats
# tests/shell/desktop-ca-proxy.bats — the certificate of the HTTPS proxy
# for apps (ADR-045), which os-desktop-cert keeps beside the desktop's own.

setup() {
    load test_helper
    load ca_setup
    ca_setup
    PROXY="${BATS_TEST_TMPDIR}/lib/proxy"
}

@test "proxy certificate: made with the desktop's, root's alone, signed by the same authority" {
    run "${CERT}" "${STATE}"
    [ "$status" -eq 0 ]
    [ "$(file_mode "${PROXY}")" = "700" ]
    [ "$(file_mode "${PROXY}/tls.key")" = "600" ]
    checks "${PROXY}/tls.crt"
    run print "${PROXY}/tls.crt"
    output_has "DNS:kura-nuc.local, DNS:localhost"
    # The intermediate is sent with it
    [ "$(grep -c 'BEGIN CERTIFICATE' "${PROXY}/tls.crt")" -eq 2 ]
    # Its own key: the desktop's is in a folder a server without rights owns
    ! cmp -s "${PROXY}/tls.key" "${STATE}/tls.key"
}

@test "proxy certificate: kept while it is good, and then nothing is reloaded" {
    "${CERT}" "${STATE}"
    local before
    before="$(sha "${PROXY}/tls.crt")"
    : > "${CALLS}"
    run "${CERT}" "${STATE}"
    [ "$status" -eq 0 ]
    [ "$(sha "${PROXY}/tls.crt")" = "${before}" ]
    [ ! -s "${CALLS}" ]
}

@test "proxy certificate: a new one is made when it is lost, and the proxy takes it" {
    "${CERT}" "${STATE}"
    local desktop
    desktop="$(sha "${STATE}/tls.crt")"
    rm "${PROXY}/tls.crt"
    : > "${CALLS}"
    run "${CERT}" "${STATE}"
    [ "$status" -eq 0 ]
    checks "${PROXY}/tls.crt"
    grep -q "try-reload-or-restart .*-proxy.service$" "${CALLS}"
    # The desktop's was good and stays
    [ "$(sha "${STATE}/tls.crt")" = "${desktop}" ]
    run grep -c "desktopd" "${CALLS}"
    [ "$output" = "0" ]
}

@test "proxy certificate: a key that is not the certificate's is replaced" {
    "${CERT}" "${STATE}"
    openssl ecparam -name prime256v1 -genkey -noout -out "${PROXY}/tls.key" 2> /dev/null
    run "${CERT}" "${STATE}"
    [ "$status" -eq 0 ]
    [ "$(openssl x509 -in "${PROXY}/tls.crt" -noout -pubkey)" = "$(openssl pkey -in "${PROXY}/tls.key" -pubout)" ]
}

@test "proxy certificate: follows the host's name" {
    "${CERT}" "${STATE}"
    DESKTOP_HOSTNAME=attic run "${CERT}" "${STATE}"
    [ "$status" -eq 0 ]
    run print "${PROXY}/tls.crt"
    output_has "DNS:attic.local"
}

@test "proxy certificate: failing to make it does not cost the desktop its own" {
    mkdir -p "${BATS_TEST_TMPDIR}/lib"
    echo "in the way" > "${PROXY}"
    run "${CERT}" "${STATE}"
    [ "$status" -eq 0 ]
    output_has "no certificate for the apps' HTTPS"
    checks "${STATE}/tls.crt"
}
