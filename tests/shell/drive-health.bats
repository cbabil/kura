#!/usr/bin/env bats
# tests/shell/drive-health.bats — drive health and sensors (ADR-039): every
# image has smartmontools, nvme-cli and lm-sensors, smartd watches the
# drives, and Kura Desktop's helper may read them.

REPO_ROOT="${BATS_TEST_DIRNAME}/../.."

# absent <grep arguments>: fails when grep finds a match. (A bare "! grep"
# in the middle of a test would not fail it.)
absent() {
    if grep "$@"; then
        echo "found, and must not be there: $*"
        return 1
    fi
}

setup() {
    load test_helper
    source "${REPO_ROOT}/scripts/common/systemd-units.sh"
    source "${REPO_ROOT}/scripts/common/drive-health.sh"
    ROOTFS="${BATS_TEST_TMPDIR}/rootfs"
    DROPIN="${ROOTFS}/usr/lib/systemd/system/smartmontools.service.d/10-kura.conf"
    mkdir -p "${ROOTFS}"
}

@test "every image installs the drive and sensor tools; upgraded devices get them too" {
    local pkg
    for pkg in smartmontools nvme-cli lm-sensors; do
        grep -qx "${pkg}" "${REPO_ROOT}/config/packages-common.list" || { echo "not in the image: ${pkg}"; return 1; }
        grep -qx "${pkg}" "${REPO_ROOT}/config/package-depends.list" || { echo "not a dependency: ${pkg}"; return 1; }
        absent -qx "${pkg}" "${REPO_ROOT}/config/packages-rpi5.list"
        absent -qx "${pkg}" "${REPO_ROOT}/config/packages-x86_64.list"
    done
}

@test "dmidecode is for the PC only (a Pi has no DMI); cpupower is not installed" {
    grep -qx dmidecode "${REPO_ROOT}/config/packages-x86_64.list"
    absent -qx dmidecode "${REPO_ROOT}/config/packages-common.list"
    absent -qx dmidecode "${REPO_ROOT}/config/packages-rpi5.list"
    absent -qx dmidecode "${REPO_ROOT}/config/package-depends.list"
    absent -rqx linux-cpupower "${REPO_ROOT}/config"
}

@test "install_drive_health: smartd is enabled" {
    run install_drive_health "${ROOTFS}" kura
    [ "$status" -eq 0 ]
    local link="${ROOTFS}/etc/systemd/system/multi-user.target.wants/smartmontools.service"
    [ -L "${link}" ]
    [ "$(readlink "${link}")" = "/usr/lib/systemd/system/smartmontools.service" ]
}

@test "install_drive_health: smartd stays up without a drive to watch (a Pi on its SD card)" {
    install_drive_health "${ROOTFS}" kura
    grep -qxF "ExecStart=" "${DROPIN}"
    grep -qxF 'ExecStart=/usr/sbin/smartd -n -q never $smartd_opts' "${DROPIN}"
    # GNU stat first: on Linux `stat -f` is about the file system and succeeds.
    [ "$(stat -c %a "${DROPIN}" 2>/dev/null || stat -f %Lp "${DROPIN}")" = "644" ]
    run grep -c "__BRAND__" "${DROPIN}"
    [ "$output" = "0" ]
}

@test "the package owns the drop-in, the image must have smartd, and the build calls the setup" {
    source "${REPO_ROOT}/scripts/packaging/kura-package.sh"
    source "${REPO_ROOT}/scripts/common/verify-rootfs.sh"
    install_drive_health "${ROOTFS}" kura
    run kura_owned "${ROOTFS}" kura
    [[ "$output" == *"usr/lib/systemd/system/smartmontools.service.d/10-kura.conf"* ]]
    rootfs_required_files kura | grep -qx "usr/sbin/smartctl"
    rootfs_required_files kura | grep -qx "usr/sbin/smartd"
    rootfs_required_files kura | grep -qx "usr/lib/systemd/system/smartmontools.service.d/10-kura.conf"
    rootfs_required_links kura | grep -qx "etc/systemd/system/multi-user.target.wants/smartmontools.service"
    file_has "${REPO_ROOT}/scripts/common/customize-rootfs.sh" 'install_drive_health "${ROOTFS}" "${BRAND}"'
}

@test "the helper may open drives for reading and no other device, and makes no device files" {
    local unit="${REPO_ROOT}/packages/os-desktop/src/os-helper.service"
    grep -qx "DevicePolicy=closed" "${unit}"
    grep -qx "DeviceAllow=block-sd r" "${unit}"
    grep -qx "DeviceAllow=block-blkext r" "${unit}"
    grep -qx "DeviceAllow=char-nvme r" "${unit}"
    absent -q "^PrivateDevices=yes" "${unit}"
    grep -qx "CapabilityBoundingSet=~CAP_MKNOD" "${unit}"
    # nothing writable, and no device class beyond the three
    [ "$(grep -c '^DeviceAllow=' "${unit}")" -eq 3 ]
    absent -Eq '^DeviceAllow=.* r?w' "${unit}"
}

@test "the boot test checks that smartd is installed and enabled" {
    file_has "${REPO_ROOT}/tests/boot/boot-checks.sh" "drives_watched()"
    file_has "${REPO_ROOT}/tests/boot/boot-test.sh" "drives_watched"
}
