#!/usr/bin/env bats
# tests/shell/migrations-nginx.bats — migration 005 of the kura package
# (scripts/common/migrations/, ADR-025): Debian's own nginx unit, which
# came with HTTPS for apps (ADR-045), is switched off once.

REPO_ROOT="${BATS_TEST_DIRNAME}/../.."

setup() {
    load test_helper
    MIG="${REPO_ROOT}/scripts/common/migrations"
    ROOT="${BATS_TEST_TMPDIR}/root"
    mkdir -p "${ROOT}/etc" "${BATS_TEST_TMPDIR}/bin"
    export MIGRATION_ROOT="${ROOT}" MIGRATION_BRAND=kura PATH="${BATS_TEST_TMPDIR}/bin:${PATH}"
}

@test "005: Debian's own nginx unit is switched off; Kura runs nginx under its own" {
    local wants="${ROOT}/etc/systemd/system/multi-user.target.wants"
    mkdir -p "${wants}" "${ROOT}/run/systemd/system"
    ln -s /usr/lib/systemd/system/nginx.service "${wants}/nginx.service"
    ln -s /usr/lib/systemd/system/kura-proxy.service "${wants}/kura-proxy.service"
    printf '#!/bin/sh\necho "systemctl $*" >> "%s/systemctl"\n' "${BATS_TEST_TMPDIR}" > "${BATS_TEST_TMPDIR}/bin/systemctl"
    chmod +x "${BATS_TEST_TMPDIR}/bin/systemctl"
    run "${MIG}/005-nginx-off.sh"
    [ "$status" -eq 0 ]
    [ ! -L "${wants}/nginx.service" ]
    [ -L "${wants}/kura-proxy.service" ]
    file_has "${BATS_TEST_TMPDIR}/systemctl" "systemctl stop nginx.service"
}

@test "005: in the image build nothing runs, so nothing is stopped" {
    printf '#!/bin/sh\necho "systemctl $*" >> "%s/systemctl"\n' "${BATS_TEST_TMPDIR}" > "${BATS_TEST_TMPDIR}/bin/systemctl"
    chmod +x "${BATS_TEST_TMPDIR}/bin/systemctl"
    run "${MIG}/005-nginx-off.sh"
    [ "$status" -eq 0 ]
    [ ! -e "${BATS_TEST_TMPDIR}/systemctl" ]
}

@test "005: an nginx the owner runs with sites of their own is left as it is" {
    local wants="${ROOT}/etc/systemd/system/multi-user.target.wants"
    mkdir -p "${wants}" "${ROOT}/run/systemd/system" "${ROOT}/etc/nginx/sites-enabled"
    ln -s /usr/lib/systemd/system/nginx.service "${wants}/nginx.service"
    touch "${ROOT}/etc/nginx/sites-enabled/default" "${ROOT}/etc/nginx/sites-enabled/blog"
    printf '#!/bin/sh\necho "systemctl $*" >> "%s/systemctl"\n' "${BATS_TEST_TMPDIR}" > "${BATS_TEST_TMPDIR}/bin/systemctl"
    chmod +x "${BATS_TEST_TMPDIR}/bin/systemctl"
    run "${MIG}/005-nginx-off.sh"
    [ "$status" -eq 0 ]
    [ -L "${wants}/nginx.service" ]
    [ ! -e "${BATS_TEST_TMPDIR}/systemctl" ]
}
