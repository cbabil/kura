#!/bin/bash
# catalog-smoke.sh — proves the App Catalog on a real Kura device, over SSH.
# For each app: install it with the command Kura Desktop runs, wait for its
# page to answer, update it, then remove it with its data. What is tried is
# this repo's kura-apps and templates, on the device's own Docker, so an app
# can be proven before the Kura that ships it is released.
#
# An app that already has a folder in /srv/apps on the device is left alone:
# the device ends as it started, also when the run is stopped half-way. Not
# for a device somebody is installing apps on at the same time: images that
# appear during the run are taken off it again.
#
# With SMOKE_HTTPS=all every app is asked over HTTPS too (catalog-smoke-https.sh).
#
# Usage: catalog-smoke.sh <ssh-host> [app...]     (make catalog-smoke HOST=...)

set -euo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CATALOG="${REPO}/packages/os-desktop/catalog"
APPS_SCRIPT="${REPO}/packages/os-desktop/src/os-apps"
BRAND="kura"
ID_RE='^[a-z][a-z0-9-]{1,30}$'
HOST_RE='^([a-z_][a-z0-9_-]*@)?[A-Za-z0-9][A-Za-z0-9.-]*$'
WAIT_TRIES=60     # how often an app's page is asked for
WAIT_SECONDS=5    # and how long between two tries
HOST=""           # the device, as ssh names it
ADDRESS=""        # the device, as a browser names it
REMOTE=""         # the folder on the device that holds what is tried
STAGE=""          # the folder here that is sent there
CURRENT=""        # the app being tried, while it is on the device
IMAGES=""         # the images the device had before
HAD_APPS=yes      # whether it had /srv/apps

# valid_host <host>: a name ssh takes as a host, never as an option
valid_host() { [[ "$1" =~ ${HOST_RE} ]]; }

# on_device <command...>: runs it on the device, over one connection kept
# open for the whole run
on_device() {
    ssh -o BatchMode=yes -o ConnectTimeout=10 -o ControlMaster=auto -o ControlPersist=60 \
        -o "ControlPath=${STAGE}/s-%C" "${HOST}" "$@"
}

# apps_cmd <arguments>: the repo's kura-apps, as root on the device
apps_cmd() { on_device sudo bash "${REMOTE}/${BRAND}-apps" "$@"; }

# shellcheck source=scripts/catalog-smoke-https.sh
source "$(dirname "${BASH_SOURCE[0]}")/catalog-smoke-https.sh"

# all_apps: every app of the catalog, one a line
all_apps() {
    local dir
    for dir in "${CATALOG}"/*/; do basename "${dir}"; done
}

# stage_files <folder>: what goes to the device, in <folder>: kura-apps as a
# device has it, and beside it the templates it reads
stage_files() {
    local stage="$1"
    mkdir -p "${stage}"
    cp -R "${CATALOG}" "${stage}/catalog"
    sed -e "s|__BRAND__|${BRAND}|g" "${APPS_SCRIPT}" > "${stage}/${BRAND}-apps"
    sed -e "s|__BRAND__|${BRAND}|g" "${APPS_SCRIPT}-files" > "${stage}/${BRAND}-apps-files"
    stage_https "${stage}"
}

# answers <port>: the app's page is served: a page, a redirect to one, or a
# request to sign in. An error page (a host the app does not trust) is not.
answers() {
    local code
    code="$(curl --silent --output /dev/null --max-time 5 --write-out '%{http_code}' "http://${ADDRESS}:$1/")" || return 1
    [[ "${code}" =~ ^([23][0-9][0-9]|401)$ ]]
}

# wait_for <port>: until the page answers, or the tries run out
wait_for() {
    local try
    for (( try = 0; try < WAIT_TRIES; try++ )); do
        ! answers "$1" || return 0
        sleep "${WAIT_SECONDS}"
    done
    return 1
}

# failed <id> <what>: says so, with the end of the app's log
failed() {
    echo "FAILED  $1: $2"
    on_device sudo docker logs --tail 20 "$1" 2>&1 | sed 's/^/        /' || true
}

# on_the_device <id>: "there" or "absent" for /srv/apps/<id>; fails when the
# device gave no answer, which is not the same as absent
on_the_device() {
    local answer
    answer="$(on_device "sudo test -e '/srv/apps/$1' && echo there || echo absent")" || return 1
    [ "${answer}" = there ] || [ "${answer}" = absent ] || return 1
    echo "${answer}"
}

# forget_images: takes off the device the images that came with the test;
# the ones it had before stay. Fails when the device could not list them.
forget_images() {
    local before now id new=()
    before=" $(echo ${IMAGES}) "
    now="$(on_device sudo docker images -q)" || return 1
    for id in ${now}; do
        [[ "${id}" =~ ^[0-9a-f]+$ ]] || continue
        case "${before}" in *" ${id} "*) ;; *) new+=("${id}") ;; esac
    done
    [ "${#new[@]}" -eq 0 ] || on_device sudo docker image rm "${new[@]}" > /dev/null
}

# take_off <id>: the app and everything of it, off the device. Only for an
# app this run put there.
take_off() {
    apps_cmd remove "$1" data || true
    on_device sudo docker rm --force "$1" > /dev/null 2>&1 || true
    on_device sudo rm -rf "/srv/apps/$1"
}

# page_ok <id> <port>: the app's page answers where it is offered: on its own
# port, or over HTTPS alone for an app that keeps that port off the network
page_ok() {
    [ "$(jq -r '.httpsOnly // false' "${CATALOG}/$1/app.json")" = true ] || { wait_for "$2"; return; }
    [ -n "$(https_port "$1")" ] && https_ok "$1"
}

# smoke_app <id>: one app, through its whole life; 0 when every step worked
smoke_app() {
    local id="$1" port there result=0
    [[ "${id}" =~ ${ID_RE} ]] && [ -f "${CATALOG}/${id}/app.json" ] || { echo "FAILED  ${id}: not in the catalog"; return 1; }
    there="$(on_the_device "${id}")" || { echo "FAILED  ${id}: the device did not say whether it has it"; return 1; }
    if [ "${there}" = there ]; then
        echo "SKIPPED ${id}: /srv/apps/${id} is already on the device"
        return 1
    fi
    port="$(jq -r .port "${CATALOG}/${id}/app.json")"
    CURRENT="${id}"
    if ! apps_cmd install "${id}" "${port}"; then
        failed "${id}" "install"
        result=1
    elif ! page_ok "${id}" "${port}"; then
        failed "${id}" "its page did not answer"
        result=1
    elif ! https_ok "${id}"; then
        failed "${id}" "its page did not answer over HTTPS"
        result=1
    elif ! apps_cmd update "${id}"; then
        failed "${id}" "update"
        result=1
    elif ! page_ok "${id}" "${port}"; then
        failed "${id}" "its page did not answer after the update"
        result=1
    fi
    if [ "${result}" -eq 0 ] && ! apps_cmd remove "${id}" data; then
        echo "FAILED  ${id}: remove"
        result=1
    fi
    # Whatever a failed step left (kura-apps keeps the data folder it made)
    [ "${result}" -eq 0 ] || take_off "${id}"
    CURRENT=""
    forget_images || echo "WARNING: images of ${id} may still be on the device"
    [ "${result}" -ne 0 ] || echo "ok      ${id}"
    return "${result}"
}

# clean_up: the device as it started, and nothing of the run left here
clean_up() {
    trap - EXIT INT TERM HUP
    if [ -n "${REMOTE}" ]; then
        [ -z "${CURRENT}" ] || take_off "${CURRENT}"
        forget_images || echo "WARNING: some images of the test are still on the device"
        [ "${HAD_APPS}" = yes ] || on_device sudo rmdir /srv/apps 2>/dev/null || true
        on_device rm -rf "${REMOTE}" || true
    fi
    ssh -o "ControlPath=${STAGE}/s-%C" -O exit "${HOST}" 2>/dev/null || true
    rm -rf "${STAGE}"
}

main() {
    local id remote bad=0
    HOST="${1:-}"
    valid_host "${HOST}" || { echo "Usage: catalog-smoke.sh <ssh-host> [app...]" >&2; exit 2; }
    shift
    ADDRESS="${HOST#*@}"
    # A short path: the connection's socket is in it, and a socket's path is short
    STAGE="$(mktemp -d /tmp/catalog-smoke.XXXXXX)"
    trap clean_up EXIT
    trap 'exit 130' INT TERM HUP
    remote="$(on_device mktemp -d /tmp/catalog-smoke.XXXXXX)"
    # What the device printed is used as a path on it: only the one asked for
    [[ "${remote}" =~ ^/tmp/catalog-smoke\.[A-Za-z0-9]{6}$ ]] || { echo "The device gave no folder to work in." >&2; exit 1; }
    stage_files "${STAGE}/files"
    COPYFILE_DISABLE=1 tar --no-xattrs -C "${STAGE}/files" -cf - . | on_device tar -C "${remote}" -xf -
    IMAGES="$(on_device sudo docker images -q)"
    on_device sudo test -d /srv/apps || HAD_APPS=no
    REMOTE="${remote}"
    # shellcheck disable=SC2046  # one word an app
    [ "$#" -gt 0 ] || set -- $(all_apps)
    for id in "$@"; do
        smoke_app "${id}" || bad=1
    done
    exit "${bad}"
}

main "$@"
