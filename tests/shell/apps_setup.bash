#!/bin/bash
# tests/shell/apps_setup.bash — kura-apps (packages/os-desktop/src/os-apps)
# sourced into a test, with a root folder of its own, the catalog in it, and
# docker, ss and chown stubbed. Shared by desktop-apps.bats and
# desktop-apps-files.bats.

REPO_ROOT="${BATS_TEST_DIRNAME}/../.."
CATALOG="${REPO_ROOT}/packages/os-desktop/catalog"

apps_setup() {
    ROOT="${BATS_TEST_TMPDIR}/root"
    CALLS="${BATS_TEST_TMPDIR}/calls"
    mkdir -p "${ROOT}/usr/lib/kura" "${ROOT}/etc" "${ROOT}/srv"
    cp -R "${CATALOG}" "${ROOT}/usr/lib/kura/catalog"
    # No template says "https" here, whatever the catalog says: a test that
    # wants one behind the proxy marks it itself
    local facts
    for facts in "${ROOT}"/usr/lib/kura/catalog/*/app.json; do
        jq 'del(.https)' "${facts}" > "${facts}.new" && mv "${facts}.new" "${facts}"
    done
    cp "$(branded apps-files)" "${ROOT}/usr/lib/kura/kura-apps-files"
    echo "Europe/Paris" > "${ROOT}/etc/timezone"
    # The HTTPS proxy's command (ADR-045): records that it was asked, and
    # fails where a test made ${ROOT}/proxy-fails
    printf '#!/bin/sh\necho "proxy-conf" >> "%s"\n[ ! -e "%s/proxy-fails" ]\n' "${CALLS}" "${ROOT}" \
        > "${ROOT}/usr/lib/kura/kura-proxy-conf"
    chmod +x "${ROOT}/usr/lib/kura/kura-proxy-conf"
    touch "${CALLS}"
    local tmp="${ROOT}/usr/lib/kura/kura-apps"   # beside its catalog, as on a device
    sed -e 's|__BRAND__|kura|g' -e '/^set -euo pipefail$/d' -e '/^main "\$@"$/d' \
        "${REPO_ROOT}/packages/os-desktop/src/os-apps" > "${tmp}"
    # shellcheck disable=SC1090
    APPS_ROOT="${ROOT}" source "${tmp}"
    ADMIN_GROUP="$(id -gn)"   # a group the test may give folders to
    chown() { log_call chown "$@"; }   # a test is not root
    BUSY=""                   # ports something listens on
    FAIL=""                   # a docker compose step that fails
    TAKEN=""                  # names a project or container of the owner's has
    OLD=""                    # apps still running under the old name kura-<id>
    # ss -Hltnu "sport = :<port>": a line when the port is one of BUSY
    ss() {
        local asked="${*: -1}"
        case " ${BUSY} " in *" ${asked##*:} "*) echo "LISTEN" ;; esac
    }
    # docker ps -aq --filter ...: a container id when the filter names one of
    # TAKEN (any project or container) or OLD (a project kura-<id>)
    docker() {
        log_call docker "$@"
        if [ "$1" = "ps" ]; then
            local name
            for name in ${TAKEN}; do case "$*" in *"=${name}"* | *"=^/${name}\$"*) echo "c0ffee" ;; esac; done
            for name in ${OLD}; do case "$*" in *"project=kura-${name}"*) echo "0dd" ;; esac; done
            return 0
        fi
        [ -z "${FAIL}" ] || case "$*" in *"${FAIL}"*) return 1 ;; esac
    }
}
