#!/usr/bin/env bats
# tests/shell/desktop.bats — Kura Desktop in the image (ADR-023, ADR-024):
# scripts/common/install-desktop.sh (the certificate is in desktop-ca.bats)

REPO_ROOT="${BATS_TEST_DIRNAME}/../.."

setup() {
    load test_helper
    ROOTFS="${BATS_TEST_TMPDIR}/rootfs"
    DIST="${BATS_TEST_TMPDIR}/dist"
    mkdir -p "${ROOTFS}/etc/kura/security" "${DIST}"
    echo '{"network_security": {"firewall_preset": "strict"}}' > "${ROOTFS}/etc/kura/security/hardening.json"
    printf '#!/bin/sh\necho desktopd\n' > "${DIST}/kura-desktopd"
    printf '#!/bin/sh\necho helper\n' > "${DIST}/kura-helper"
    printf '#!/bin/sh\necho agent\n' > "${DIST}/kura-agent"
    export OS_BRAND=kura OS_NAME=Kura
    INSTALL="${REPO_ROOT}/scripts/common/install-desktop.sh"
}

units() { echo "${ROOTFS}/usr/lib/systemd/system"; }

# ---- install-desktop.sh ----

@test "install: the two programs go to /usr/lib/kura, executable" {
    run "${INSTALL}" "${ROOTFS}" "${REPO_ROOT}/packages" "${DIST}"
    [ "$status" -eq 0 ]
    [ -x "${ROOTFS}/usr/lib/kura/kura-desktopd" ]
    [ -x "${ROOTFS}/usr/lib/kura/kura-helper" ]
    [ -x "${ROOTFS}/usr/lib/kura/kura-agent" ]
    [ -x "${ROOTFS}/usr/lib/kura/kura-desktop-cert" ]
    [ -x "${ROOTFS}/usr/lib/kura/kura-settings" ]
    [ -x "${ROOTFS}/usr/lib/kura/kura-apps" ]
    run grep -c "__BRAND__" "${ROOTFS}/usr/lib/kura/kura-apps" "${ROOTFS}/usr/lib/kura/kura-apps-files"
    [ "${lines[0]##*:}" = "0" ]
    [ "${lines[1]##*:}" = "0" ]
    # the catalog's templates, as the repository has them
    cmp "${REPO_ROOT}/packages/os-desktop/catalog/jellyfin/compose.yaml" "${ROOTFS}/usr/lib/kura/catalog/jellyfin/compose.yaml"
    [ "$(find "${ROOTFS}/usr/lib/kura/catalog" -name app.json | wc -l)" -ge 6 ]
    ! grep -q '__BRAND' "${ROOTFS}/usr/lib/kura/kura-settings"
}

@test "install: an address change left unconfirmed by a restart is undone at boot" {
    run "${INSTALL}" "${ROOTFS}" "${REPO_ROOT}/packages" "${DIST}"
    [ "$status" -eq 0 ]
    local unit="$(units)/kura-network-pending.service"
    file_has "${unit}" "ConditionPathExists=/var/lib/kura/network-previous.json"
    file_has "${unit}" "ExecStart=/usr/lib/kura/kura-settings network-revert"
    [ -L "${ROOTFS}/etc/systemd/system/multi-user.target.wants/kura-network-pending.service" ]
}

@test "install: the desktop is announced on the local network as an HTTPS service" {
    run "${INSTALL}" "${ROOTFS}" "${REPO_ROOT}/packages" "${DIST}"
    [ "$status" -eq 0 ]
    local service="${ROOTFS}/etc/avahi/services/kura-desktop.service"
    file_has "${service}" "<type>_https._tcp</type>"
    file_has "${service}" "<port>443</port>"
    file_has "${service}" "Kura Desktop on %h"
}

@test "install: units, D-Bus policy, user and state folder, branded" {
    run "${INSTALL}" "${ROOTFS}" "${REPO_ROOT}/packages" "${DIST}"
    [ "$status" -eq 0 ]
    for unit in kura-desktopd kura-helper kura-desktop-cert; do
        [ -f "$(units)/${unit}.service" ]
    done
    file_has "${ROOTFS}/usr/share/dbus-1/system.d/io.kura.Helper.conf" '<policy user="kura-desktop">'
    file_has "${ROOTFS}/usr/lib/sysusers.d/kura-desktop.conf" "u kura-desktop"
    file_has "${ROOTFS}/usr/lib/tmpfiles.d/kura-desktop.conf" "/var/lib/kura/desktop"
    run grep -rl "__BRAND" "$(units)" "${ROOTFS}/usr/share/dbus-1" "${ROOTFS}/usr/lib/sysusers.d" \
        "${ROOTFS}/usr/lib/tmpfiles.d" "${ROOTFS}/usr/lib/kura"
    [ "$status" -ne 0 ]
}

@test "install: the units start at boot" {
    run "${INSTALL}" "${ROOTFS}" "${REPO_ROOT}/packages" "${DIST}"
    [ "$status" -eq 0 ]
    for unit in kura-desktopd kura-helper kura-desktop-cert; do
        [ "$(readlink "${ROOTFS}/etc/systemd/system/multi-user.target.wants/${unit}.service")" = \
          "/usr/lib/systemd/system/${unit}.service" ]
    done
    # ...and the certificate is looked at every week (ADR-044)
    [ "$(readlink "${ROOTFS}/etc/systemd/system/timers.target.wants/kura-desktop-cert.timer")" = \
      "/usr/lib/systemd/system/kura-desktop-cert.timer" ]
    [ -f "${ROOTFS}/usr/lib/kura/kura-desktop-ca" ]
    # HTTPS for apps (ADR-045): the command, the fixed configuration, the unit
    [ -x "${ROOTFS}/usr/lib/kura/kura-proxy-conf" ]
    grep -q "ssl_certificate /var/lib/kura/proxy/tls.crt;" "${ROOTFS}/usr/lib/kura/kura-proxy.conf"
    [ -L "${ROOTFS}/etc/systemd/system/multi-user.target.wants/kura-proxy.service" ]
    grep -q "^ConditionPathExists=/var/lib/kura/proxy/nginx.conf$" "${ROOTFS}/usr/lib/systemd/system/kura-proxy.service"
    grep -q "^ConditionPathExists=/var/lib/kura/proxy/tls.crt$" "${ROOTFS}/usr/lib/systemd/system/kura-proxy.service"
    grep -q '^ExecStart=/usr/sbin/nginx -c /var/lib/kura/proxy/nginx.conf -g "daemon off;"$' "${ROOTFS}/usr/lib/systemd/system/kura-proxy.service"
    # The unit runs again whenever asked: it has nothing that says "done"
    ! grep -q "ConditionPathExists\|RemainAfterExit" "$(units)/kura-desktop-cert.service"
    # It cannot hang the boot, and writes only where its files are
    file_has "$(units)/kura-desktop-cert.service" "TimeoutStartSec=120"
    file_has "$(units)/kura-desktop-cert.service" "ProtectSystem=strict"
    file_has "$(units)/kura-desktop-cert.service" "ReadWritePaths=/var/lib/kura /run"
    # A reload that came too early or to an older desktop ends it: it comes back
    file_has "$(units)/kura-desktopd.service" "Restart=always"
    file_has "$(units)/kura-desktopd.service" "ExecReload=/bin/kill -HUP \$MAINPID"
    # ...and running it again does not restart the desktop
    ! grep -q "^Requires=.*desktop-cert" "$(units)/kura-desktopd.service"
    file_has "$(units)/kura-desktopd.service" "Wants=kura-desktop-cert.service"
}

@test "install: tells the firewall to open the desktop's port" {
    run "${INSTALL}" "${ROOTFS}" "${REPO_ROOT}/packages" "${DIST}"
    [ "$status" -eq 0 ]
    [ "$(jq -r '.network_security.desktop' "${ROOTFS}/etc/kura/security/hardening.json")" = "true" ]
    [ "$(jq -r '.network_security.firewall_preset' "${ROOTFS}/etc/kura/security/hardening.json")" = "strict" ]
}

@test "install: the server runs unprivileged, with only the right to bind 443" {
    run "${INSTALL}" "${ROOTFS}" "${REPO_ROOT}/packages" "${DIST}"
    local d; d="$(units)/kura-desktopd.service"
    file_has "${d}" "User=kura-desktop"
    file_has "${d}" "AmbientCapabilities=CAP_NET_BIND_SERVICE"
    file_has "${d}" "CapabilityBoundingSet=CAP_NET_BIND_SERVICE"
    file_has "${d}" "NoNewPrivileges=yes"
    file_has "${d}" "ProtectSystem=strict"
    file_has "${d}" "ReadWritePaths=/var/lib/kura/desktop"
    file_has "$(units)/kura-helper.service" "BusName=io.kura.Helper"
}

@test "install: missing programs stop the build with the reason" {
    rm "${DIST}/kura-helper"
    run "${INSTALL}" "${ROOTFS}" "${REPO_ROOT}/packages" "${DIST}"
    [ "$status" -ne 0 ]
    output_has "kura-helper"
}

@test "install: OS_DESKTOP=false leaves the desktop out" {
    OS_DESKTOP=false run "${INSTALL}" "${ROOTFS}" "${REPO_ROOT}/packages" "${DIST}"
    [ "$status" -eq 0 ]
    [ ! -e "${ROOTFS}/usr/lib/kura/kura-desktopd" ]
    [ "$(jq -r '.network_security.desktop // false' "${ROOTFS}/etc/kura/security/hardening.json")" = "false" ]
}
