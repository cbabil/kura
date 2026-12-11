#!/usr/bin/env bats
# tests/shell/desktop-ca.bats — Kura's own certificate authority and the
# desktop's certificate it signs (packages/os-desktop/src/os-desktop-ca and
# os-desktop-cert, ADR-044). Real openssl; systemctl is a stand-in that
# records what it is asked.

setup() {
    load test_helper
    load ca_setup
    ca_setup
}

@test "authority: a root and one intermediate are made, and the root's key is gone" {
    run "${CERT}" "${STATE}"
    [ "$status" -eq 0 ]
    [ -f "${CA}/root.crt" ] && [ -f "${CA}/intermediate.crt" ]
    [ "$(file_mode "${CA}")" = "700" ]
    [ "$(file_mode "${CA}/intermediate.key")" = "600" ]
    run find "${BATS_TEST_TMPDIR}" -name 'root.key'
    [ -z "$output" ]
    run openssl verify -x509_strict -CAfile "${CA}/root.crt" "${CA}/intermediate.crt"
    [ "$status" -eq 0 ]
}

@test "authority: the intermediate may only sign names of the home network" {
    "${CERT}" "${STATE}"
    run print "${CA}/intermediate.crt"
    output_has "Name Constraints: critical"
    output_has "DNS:local"
    output_has "DNS:localhost"
    output_has "IP:0.0.0.0/0.0.0.0"
    output_has "pathlen:0"
    # One it signs for a public name is refused by whoever trusts the root
    local t="${BATS_TEST_TMPDIR}/evil"
    mkdir "${t}"
    printf 'subjectAltName=DNS:bank.example.com\n' > "${t}/ext"
    openssl req -new -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 -nodes -keyout "${t}/k" -out "${t}/csr" -subj "/CN=bank.example.com" 2> /dev/null
    openssl x509 -req -in "${t}/csr" -CA "${CA}/intermediate.crt" -CAkey "${CA}/intermediate.key" -CAcreateserial \
        -days 30 -extfile "${t}/ext" -out "${t}/crt" 2> /dev/null
    run checks "${t}/crt"
    [ "$status" -ne 0 ]
}

@test "certificate: signed by the authority, for the host's names, for 397 days" {
    run "${CERT}" "${STATE}"
    [ "$status" -eq 0 ]
    [ "$(file_mode "${STATE}/tls.key")" = "600" ]
    run checks "${STATE}/tls.crt"
    [ "$status" -eq 0 ]
    run openssl x509 -in "${STATE}/tls.crt" -noout -ext subjectAltName
    output_has "DNS:kura-nuc.local"
    output_has "DNS:localhost"
    # More than 396 days are left, and not 398
    openssl x509 -in "${STATE}/tls.crt" -noout -checkend $((396 * 86400))
    ! openssl x509 -in "${STATE}/tls.crt" -noout -checkend $((398 * 86400))
    # The file holds the intermediate too: a browser is sent the chain
    [ "$(grep -c 'BEGIN CERTIFICATE' "${STATE}/tls.crt")" = "2" ]
}

@test "certificate: the console's fingerprint is the certificate's, as a browser's warning shows it" {
    "${CERT}" "${STATE}"
    [ "$(cat "${STATE}/fingerprint")" = "$(sha "${STATE}/tls.crt")" ]
    DESKTOP_HOSTNAME=attic "${CERT}" "${STATE}"
    [ "$(cat "${STATE}/fingerprint")" = "$(sha "${STATE}/tls.crt")" ]
}

@test "certificate: what the owner downloads is the authority's root, with its fingerprint" {
    "${CERT}" "${STATE}"
    cmp "${STATE}/ca.crt" "${CA}/root.crt"
    [ "$(cat "${STATE}/ca-fingerprint")" = "$(sha "${CA}/root.crt")" ]
    [ "$(file_mode "${STATE}/ca.crt")" = "644" ]
}

@test "certificate: a second run changes nothing and asks for no reload" {
    "${CERT}" "${STATE}"
    local leaf root
    leaf="$(sha "${STATE}/tls.crt")"; root="$(sha "${CA}/root.crt")"
    : > "${CALLS}"
    run "${CERT}" "${STATE}"
    [ "$status" -eq 0 ]
    [ "$(sha "${STATE}/tls.crt")" = "${leaf}" ] && [ "$(sha "${CA}/root.crt")" = "${root}" ]
    [ ! -s "${CALLS}" ]
}

@test "certificate: a new one makes the desktop take it, without waiting for it" {
    "${CERT}" "${STATE}"
    grep -q "^systemctl --no-block try-reload-or-restart .*-desktopd.service$" "${CALLS}"
}

@test "certificate: one with under 30 days left is replaced, the authority is not" {
    DESKTOP_CERT_DAYS=20 "${CERT}" "${STATE}"
    local leaf root
    leaf="$(sha "${STATE}/tls.crt")"; root="$(sha "${CA}/root.crt")"
    "${CERT}" "${STATE}"
    [ "$(sha "${STATE}/tls.crt")" != "${leaf}" ]
    [ "$(sha "${CA}/root.crt")" = "${root}" ]
    checks "${STATE}/tls.crt"
}

@test "certificate: one for another host name is replaced, the authority is not" {
    "${CERT}" "${STATE}"
    local root; root="$(sha "${CA}/root.crt")"
    DESKTOP_HOSTNAME=attic "${CERT}" "${STATE}"
    run openssl x509 -in "${STATE}/tls.crt" -noout -ext subjectAltName
    output_has "DNS:attic.local"
    [ "$(sha "${CA}/root.crt")" = "${root}" ]
}

@test "certificate: the self-signed one of an older Kura is replaced" {
    mkdir -p "${STATE}"
    openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 -nodes -keyout "${STATE}/tls.key" \
        -out "${STATE}/tls.crt" -days 3650 -subj "/CN=kura-nuc.local" \
        -addext "subjectAltName=DNS:kura-nuc.local,DNS:kura-nuc,DNS:localhost" 2> /dev/null
    run "${CERT}" "${STATE}"
    [ "$status" -eq 0 ]
    checks "${STATE}/tls.crt"
    file_has "${CALLS}" "try-reload-or-restart"
}

@test "certificate: the state folder is the server's too (0750: root's would shut it out)" {
    printf '#!/bin/sh\necho "$@" >> "%s/chown-calls"\n' "${BATS_TEST_TMPDIR}" > "${BATS_TEST_TMPDIR}/bin/chown"
    chmod +x "${BATS_TEST_TMPDIR}/bin/chown"
    run "${CERT}" "${STATE}" kura-desktop
    [ "$status" -eq 0 ]
    grep -qx "kura-desktop:kura-desktop ${STATE}" "${BATS_TEST_TMPDIR}/chown-calls"
    [ "$(file_mode "${STATE}")" = "750" ]
    # The authority stays root's alone: only what is staged for the desktop is given
    ! grep -v " ${CA}/.stage\.[A-Za-z0-9]*/" "${BATS_TEST_TMPDIR}/chown-calls" | grep -q "${CA}"
}

@test "certificate: a hostname that is not a plain name is refused" {
    DESKTOP_HOSTNAME='bad;name' run "${CERT}" "${STATE}"
    [ "$status" -ne 0 ]
    [ ! -e "${STATE}/tls.key" ] && [ ! -e "${CA}" ]
}
