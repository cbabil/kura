#!/bin/bash
# scripts/common/drive-health.sh — drive health (ADR-039): smartd watches the
# drives of every image.
#
# Debian's unit runs smartd so that it leaves with an error when it finds no
# drive with SMART (a Pi on its SD card), which systemd would show as a
# failed unit. Kura's drop-in keeps it running instead (-q never): it then
# waits, and takes up a drive after a restart. The drop-in is a file of the
# kura package, so a device that upgrades with apt runs smartd the same way
# as a new image. /etc/smartd.conf and /etc/default/smartmontools stay
# Debian's.
#
# Source this file after systemd-units.sh; it defines functions only.

# install_drive_health <rootfs> <brand>
install_drive_health() {
    local rootfs="$1" brand="$2" dropin
    dropin="${rootfs}/usr/lib/systemd/system/smartmontools.service.d"
    install -d "${dropin}"
    cat > "${dropin}/10-${brand}.conf" <<DROPIN
# ${brand}: smartd stays up when there is no drive to watch (ADR-039)
[Service]
ExecStart=
ExecStart=/usr/sbin/smartd -n -q never \$smartd_opts
DROPIN
    chmod 0644 "${dropin}/10-${brand}.conf"
    enable_unit "${rootfs}" multi-user.target /usr/lib/systemd/system/smartmontools.service
}
