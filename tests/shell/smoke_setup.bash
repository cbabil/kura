#!/bin/bash
# tests/shell/smoke_setup.bash — scripts/catalog-smoke.sh sourced into a
# test, with the device (ssh) and the app's page (curl) stubbed.

smoke_setup() {
    CALLS="${BATS_TEST_TMPDIR}/calls"
    touch "${CALLS}"
    local tmp="${BATS_TEST_TMPDIR}/smoke.sh"
    sed -e '/^set -euo pipefail$/d' -e '/^main "\$@"$/d' "${REPO_ROOT}/scripts/catalog-smoke.sh" > "${tmp}"
    cp "${REPO_ROOT}/scripts/catalog-smoke-https.sh" "${BATS_TEST_TMPDIR}/catalog-smoke-https.sh"
    # shellcheck disable=SC1090
    source "${tmp}"
    STAGE="${BATS_TEST_TMPDIR}"
    # sourced from a copy, the script would look for the repo beside the copy
    CATALOG="${REPO_ROOT}/packages/os-desktop/catalog"
    APPS_SCRIPT="${REPO_ROOT}/packages/os-desktop/src/os-apps"
    HOST="admin@10.0.0.9"
    ADDRESS="10.0.0.9"
    REMOTE="/tmp/smoke.x"
    WAIT_TRIES=2
    WAIT_SECONDS=0
    THERE=""      # apps with a folder in /srv/apps on the device
    FAIL=""       # a kura-apps step that fails
    IMAGES=""     # the images the device had before the run
    NOW=""        # the images it has now
    DEAF=""       # yes: the device answers nothing it is asked
    ANSWERS=yes   # yes, no, or the HTTP status the app's page answers with
    TLS=""        # the HTTPS port the device says the app has
    HTTPS=yes     # as ANSWERS, for the app's page over HTTPS
    NAMED="kura-nuc"   # what the device says its name is
    # what the device is asked: logged, and answered from the test's settings
    on_device() {
        local asked="$*"
        log_call "device ${asked}"
        [ -z "${DEAF}" ] || return 255
        local id
        case "${asked}" in
            "sudo test -e '/srv/apps/"*)
                id="${asked#*apps/}"
                case " ${THERE} " in *" ${id%%\'*} "*) echo there ;; *) echo absent ;; esac
                return 0 ;;
        esac
        [ "${asked}" != "sudo docker images -q" ] || { printf '%s\n' ${NOW}; return 0; }
        [ "${asked}" != "hostname" ] || { echo "${NAMED}"; return 0; }
        case "${asked}" in *KURA_TLS_PORT*) echo "${TLS}"; return 0 ;; esac
        [ -z "${FAIL}" ] || case "${asked}" in *"kura-apps ${FAIL} "*) return 1 ;; esac
    }
    # curl --write-out '%{http_code}': the status, or no answer at all
    curl() {
        log_call "curl $*"
        local how="${ANSWERS}"
        case "$*" in *"/ca.crt") echo "-----BEGIN CERTIFICATE-----" > "${STAGE}/ca.crt"; return 0 ;; *"https://"*) how="${HTTPS}" ;; esac
        case "${how}" in yes) echo 200 ;; no) echo 000; return 7 ;; *) echo "${ANSWERS}" ;; esac
    }
}
