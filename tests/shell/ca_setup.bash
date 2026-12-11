# tests/shell/ca_setup.bash — what the tests of Kura's certificate authority
# share (desktop-ca.bats, desktop-ca-safety.bats): the folders, a systemctl
# that records what it is asked, and ways to look at a certificate.

ca_setup() {
    CERT="${BATS_TEST_DIRNAME}/../../packages/os-desktop/src/os-desktop-cert"
    STATE="${BATS_TEST_TMPDIR}/lib/desktop"
    CA="${BATS_TEST_TMPDIR}/lib/ca"
    CALLS="${BATS_TEST_TMPDIR}/calls"
    mkdir -p "${BATS_TEST_TMPDIR}/bin"
    printf '#!/bin/sh\necho "systemctl $*" >> "%s"\n' "${CALLS}" > "${BATS_TEST_TMPDIR}/bin/systemctl"
    chmod +x "${BATS_TEST_TMPDIR}/bin/systemctl"
    : > "${CALLS}"
    # Where the root's key is made: /run (memory) on a device
    mkdir -p "${BATS_TEST_TMPDIR}/run"
    export PATH="${BATS_TEST_TMPDIR}/bin:${PATH}" DESKTOP_HOSTNAME=kura-nuc DESKTOP_CA_SCRATCH="${BATS_TEST_TMPDIR}/run"
}

# print <file>: the first certificate in it, as text
print() { openssl x509 -in "$1" -noout -text; }
# checks <file>: verifies the first certificate in it against the authority
checks() { openssl verify -x509_strict -CAfile "${CA}/root.crt" -untrusted "${CA}/intermediate.crt" "$1"; }
sha() { openssl x509 -in "$1" -noout -fingerprint -sha256 | cut -d= -f2; }

