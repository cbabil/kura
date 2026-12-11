#!/bin/bash
# catalog-smoke-https.sh — the part of catalog-smoke.sh that asks an app
# over HTTPS (ADR-045). Sourced by it; uses its on_device, HOST, ADDRESS,
# STAGE, CATALOG, BRAND and its waiting times.
#
# The device must run a Kura that has the proxy (its unit and nginx): what
# is sent there is this repo's proxy command and fixed configuration, not
# the unit.

NAME=""   # the device's host name, which its certificate is for
NAME_RE='^[A-Za-z0-9]([A-Za-z0-9-]{0,61}[A-Za-z0-9])?$'

# stage_https <folder>: the proxy's command and fixed configuration beside
# kura-apps; with SMOKE_HTTPS=all every template says "https"
stage_https() {
    local stage="$1" src facts
    src="$(dirname "${APPS_SCRIPT}")"
    sed -e "s|__BRAND__|${BRAND}|g" "${src}/os-proxy-conf" > "${stage}/${BRAND}-proxy-conf"
    sed -e "s|__BRAND__|${BRAND}|g" "${src}/proxy.conf" > "${stage}/${BRAND}-proxy.conf"
    chmod +x "${stage}/${BRAND}-proxy-conf"
    [ "${SMOKE_HTTPS:-}" = all ] || return 0
    for facts in "${stage}"/catalog/*/app.json; do
        jq '.https = true' "${facts}" > "${facts}.new" && mv "${facts}.new" "${facts}"
    done
}

# https_port <id>: the HTTPS port the app has on the device; nothing when
# it has none
https_port() {
    local port
    port="$(on_device "sudo sed -n 's/^KURA_TLS_PORT=//p' '/srv/apps/$1/.env'")" || return 1
    [[ "${port}" =~ ^[0-9]{5}$ ]] && echo "${port}" || true
}

# trust: the device's name and the certificate it hands out, once a run
trust() {
    if [ -z "${NAME}" ]; then
        NAME="$(on_device hostname)" || return 1
        [[ "${NAME}" =~ ${NAME_RE} ]] || { NAME=""; return 1; }
    fi
    [ -s "${STAGE}/ca.crt" ] ||
        curl --silent --insecure --max-time 10 --output "${STAGE}/ca.crt" "https://${ADDRESS}/ca.crt" || return 1
    grep -q "BEGIN CERTIFICATE" "${STAGE}/ca.crt"
}

# answers_https <port>: the app's page over HTTPS, for a client that trusts
# only Kura's certificate and asks by the device's name
answers_https() {
    local code
    code="$(curl --silent --output /dev/null --max-time 5 --cacert "${STAGE}/ca.crt" \
        --connect-to "${NAME}.local:$1:${ADDRESS}:$1" --write-out '%{http_code}' "https://${NAME}.local:$1/")" || return 1
    [[ "${code}" =~ ^([23][0-9][0-9]|401)$ ]]
}

# https_ok <id>: an app with an HTTPS port answers there; one without has
# nothing to prove
https_ok() {
    local port try
    port="$(https_port "$1")" || return 1
    [ -n "${port}" ] || return 0
    trust || return 1
    for (( try = 0; try < WAIT_TRIES; try++ )); do
        ! answers_https "${port}" || return 0
        sleep "${WAIT_SECONDS}"
    done
    return 1
}
