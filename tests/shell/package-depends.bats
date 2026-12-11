#!/usr/bin/env bats
# tests/shell/package-depends.bats — what the kura package depends on
# (config/package-depends.list) against what an image installs
# (config/packages-common.list). The image build installs the package with
# dpkg, which fetches nothing: a dependency the image does not have fails
# the build ("kura depends on nginx; however: Package nginx is not
# installed", seen in CI).

REPO_ROOT="${BATS_TEST_DIRNAME}/../.."

@test "every package kura depends on is in the image before kura is installed" {
    local package missing=""
    while IFS= read -r package; do
        grep -qx "${package}" "${REPO_ROOT}/config/packages-common.list" || missing+=" ${package}"
    done < <(grep -v '^#' "${REPO_ROOT}/config/package-depends.list" | grep .)
    [ -z "${missing}" ] || { echo "not in the image:${missing}"; return 1; }
}
