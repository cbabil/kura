#!/bin/bash
# 005-nginx-off — HTTPS for apps (ADR-045) brought Debian's nginx as a
# dependency. Debian turns its own unit on with it: a web server on port
# 80 with a welcome page, which Kura has no use for (the firewall does not
# open that port either). It is switched off and stopped here, once; Kura
# runs nginx under its own unit, __BRAND__-proxy.service, with its own
# configuration. An owner who turns Debian's unit on again afterwards
# keeps it: this runs once. So does an owner who already ran nginx with
# sites of their own.
#
# Run by the kura package (pkg-hooks.sh run_migrations), on a device and
# in the image build, where nothing runs and there is nothing to stop.

ROOT="${MIGRATION_ROOT:-}"

for site in "${ROOT}"/etc/nginx/sites-enabled/*; do
    [ -e "${site}" ] || [ -L "${site}" ] || continue
    [ "$(basename "${site}")" = default ] || exit 0
done
rm -f "${ROOT}/etc/systemd/system/multi-user.target.wants/nginx.service"
if [ -d "${ROOT}/run/systemd/system" ]; then
    systemctl stop nginx.service 2> /dev/null || true
fi
