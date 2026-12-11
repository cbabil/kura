#!/bin/bash
# catalog-check.sh — asks the registries whether every image the App Catalog
# pins is there, with a build for each processor Kura runs on: the PC
# (amd64) and the Raspberry Pi 5 (arm64). An app is proven on one device
# (make catalog-smoke); this is what says it can install on the other.
#
# Needs docker, jq and a network. Usage: catalog-check.sh   (make catalog-check)

set -euo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CATALOG="${REPO}/packages/os-desktop/catalog"
ARCHS="amd64 arm64"
TRIES=3                       # a registry that does not answer is asked again
PAUSE="${CHECK_PAUSE:-5}"     # seconds between two tries

# check_image <image>: prints "ok", "MISSING" or "NO <processor>" and the
# image; fails for the last two
check_image() {
    local image="$1" manifest="" arch try
    for (( try = 1; try <= TRIES; try++ )); do
        manifest="$(docker manifest inspect "${image}" 2> /dev/null)" && break
        manifest=""
        [ "${try}" -eq "${TRIES}" ] || sleep "${PAUSE}"
    done
    if [ -z "${manifest}" ]; then
        echo "MISSING ${image}"
        return 1
    fi
    for arch in ${ARCHS}; do
        if ! jq -e --arg arch "${arch}" 'any(.manifests[]?; .platform.architecture == $arch)' <<< "${manifest}" > /dev/null; then
            echo "NO ${arch} ${image}"
            return 1
        fi
    done
    echo "ok      ${image}"
}

main() {
    local image failed=0
    while IFS= read -r image; do
        check_image "${image}" || failed=1
    done < <(sed -n 's/^    image: //p' "${CATALOG}"/*/compose.yaml | sort -u)
    exit "${failed}"
}

main "$@"
