#!/usr/bin/env bats
# tests/shell/desktop-ca-safety.bats — os-desktop-cert runs as root, and the
# desktop's folder belongs to the server, which has no rights (ADR-044).
# Nothing a server gone wrong puts there may lead root anywhere; and what
# can go wrong half-way is put right by the next run.

setup() {
    load test_helper
    load ca_setup
    ca_setup
}

@test "safety: links planted in the desktop's folder are replaced, never followed" {
    "${CERT}" "${STATE}"
    local victim="${BATS_TEST_TMPDIR}/victim" name
    mkdir "${victim}"
    echo "root's file" > "${victim}/file"
    rm "${STATE}/ca.crt" "${STATE}/tls.crt"
    for name in ca.crt ca-fingerprint tls.crt tls.key fingerprint ca.crt.new ca-fingerprint.new; do
        rm -f "${STATE:?}/${name}"
        ln -s "${victim}/file" "${STATE}/${name}"
    done
    ln -s "${victim}" "${STATE}/fingerprint.new"
    run "${CERT}" "${STATE}"
    [ "$status" -eq 0 ]
    [ "$(cat "${victim}/file")" = "root's file" ]
    [ "$(ls "${victim}")" = "file" ]
    for name in ca.crt ca-fingerprint tls.crt tls.key fingerprint; do
        [ -f "${STATE}/${name}" ] && [ ! -L "${STATE}/${name}" ]
    done
    checks "${STATE}/tls.crt"
}

@test "safety: nothing is made in the desktop's folder, only moved into it" {
    "${CERT}" "${STATE}"
    # No work folder of root's is left there, or was ever needed there
    run find "${STATE}" -mindepth 1 -maxdepth 1 -name '.*'
    [ -z "$output" ]
    run find "${CA}" -mindepth 1 -maxdepth 1 -name '.*'
    [ -z "$output" ]
}

@test "safety: a key that is not the certificate's is replaced with it" {
    "${CERT}" "${STATE}"
    local leaf; leaf="$(sha "${STATE}/tls.crt")"
    openssl genpkey -algorithm EC -pkeyopt ec_paramgen_curve:prime256v1 -out "${STATE}/tls.key" 2> /dev/null
    "${CERT}" "${STATE}"
    [ "$(sha "${STATE}/tls.crt")" != "${leaf}" ]
    [ "$(openssl x509 -in "${STATE}/tls.crt" -noout -pubkey)" = "$(openssl pkey -in "${STATE}/tls.key" -pubout)" ]
}

@test "safety: without memory to make the root's key in, no authority is made" {
    DESKTOP_CA_SCRATCH="${BATS_TEST_TMPDIR}/none" run "${CERT}" "${STATE}"
    [ "$status" -ne 0 ]
    [ ! -e "${CA}/root.crt" ] && [ ! -e "${STATE}/tls.crt" ]
    run find "${BATS_TEST_TMPDIR}" / -maxdepth 1 -name 'root.key'
    [ -z "$output" ]
}

@test "safety: an authority that lost a part is remade, and that is said" {
    "${CERT}" "${STATE}"
    local root; root="$(sha "${CA}/root.crt")"
    rm "${CA}/intermediate.key"
    run "${CERT}" "${STATE}"
    [ "$status" -eq 0 ]
    output_has "every device has to trust the new one"
    [ "$(sha "${CA}/root.crt")" != "${root}" ]
    checks "${STATE}/tls.crt"
}
