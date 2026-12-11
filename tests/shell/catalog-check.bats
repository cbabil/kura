#!/usr/bin/env bats
# tests/shell/catalog-check.bats — scripts/catalog-check.sh, which asks the
# registries whether every image the App Catalog pins exists, for the PC
# (amd64) and for the Raspberry Pi 5 (arm64). docker is a stand-in here.

REPO_ROOT="${BATS_TEST_DIRNAME}/../.."

setup() {
    load test_helper
    STUB="${BATS_TEST_TMPDIR}/bin"
    mkdir -p "${STUB}"
    # docker manifest inspect <image>: the processors in ARCHS, or nothing
    # and a failure for the image named in GONE; ONLY_AMD64 names an image
    # that has no arm64 build
    cat > "${STUB}/docker" <<'STUB'
#!/bin/bash
image="${*: -1}"
[ "${image}" != "${GONE:-}" ] || exit 1
archs='"amd64","arm64"'
[ "${image}" != "${ONLY_AMD64:-}" ] || archs='"amd64"'
echo "{\"manifests\":[$(for a in ${archs//,/ }; do printf '{"platform":{"architecture":%s}},' "${a}"; done | sed 's/,$//')]}"
STUB
    chmod +x "${STUB}/docker"
    check() { CHECK_PAUSE=0 PATH="${STUB}:${PATH}" run "${REPO_ROOT}/scripts/catalog-check.sh"; }
}

@test "catalog-check: every pinned image that is there for both processors passes" {
    check
    [ "$status" -eq 0 ]
    output_has "ok      jellyfin/jellyfin:"
    # An app of several containers has each of its images asked for
    output_has "ok      ghcr.io/immich-app/postgres:"
    [[ "$output" != *MISSING* ]]
}

@test "catalog-check: an image its registry does not have fails the check" {
    GONE="$(sed -n 's/^    image: //p' "${REPO_ROOT}/packages/os-desktop/catalog/gitea/compose.yaml")"
    export GONE
    check
    [ "$status" -eq 1 ]
    output_has "MISSING ${GONE}"
    output_has "ok      jellyfin/jellyfin:"
}

@test "catalog-check: an image without a build for the Raspberry Pi fails the check" {
    ONLY_AMD64="$(sed -n 's/^    image: //p' "${REPO_ROOT}/packages/os-desktop/catalog/kavita/compose.yaml")"
    export ONLY_AMD64
    check
    [ "$status" -eq 1 ]
    output_has "NO arm64 ${ONLY_AMD64}"
}

@test "catalog-check: a registry that does not answer once is asked again" {
    # seen in CI: the same image was there half a minute before
    ONCE="$(sed -n 's/^    image: //p' "${REPO_ROOT}/packages/os-desktop/catalog/syncthing/compose.yaml")"
    export ONCE MARK="${BATS_TEST_TMPDIR}/asked"
    sed -i.bak '2a\
if [ "${*: -1}" = "${ONCE:-}" ] \&\& [ ! -e "${MARK}" ]; then touch "${MARK}"; exit 1; fi
' "${STUB}/docker"
    check
    [ "$status" -eq 0 ]
    output_has "ok      ${ONCE}"
    [ -e "${MARK}" ]
}
