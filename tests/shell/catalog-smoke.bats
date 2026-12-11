#!/usr/bin/env bats
# tests/shell/catalog-smoke.bats — scripts/catalog-smoke.sh, which proves the
# App Catalog's templates on a real Kura device: install, the page answers,
# update, remove with the data. ssh and curl are stubbed.

REPO_ROOT="${BATS_TEST_DIRNAME}/../.."

setup() {
    load test_helper
    load smoke_setup
    smoke_setup
}

@test "smoke: an app is installed, asked for its page, updated and removed with its data" {
    run smoke_app jellyfin
    [ "$status" -eq 0 ]
    output_has "ok      jellyfin"
    run cat "${CALLS}"
    output_has "sudo bash /tmp/smoke.x/kura-apps install jellyfin 8096"
    output_has "curl"
    output_has "http://10.0.0.9:8096/"
    output_has "sudo bash /tmp/smoke.x/kura-apps update jellyfin"
    output_has "sudo bash /tmp/smoke.x/kura-apps remove jellyfin data"
}

@test "smoke: the steps come in order" {
    smoke_app gitea
    run grep -n "kura-apps" "${CALLS}"
    matches "${lines[0]}" "*install gitea 3003"
    matches "${lines[1]}" "*update gitea"
    matches "${lines[2]}" "*remove gitea data"
}

@test "smoke: an app that already has a folder on the device is left alone" {
    THERE="jellyfin"
    run smoke_app jellyfin
    [ "$status" -ne 0 ]
    output_has "SKIPPED jellyfin"
    run grep -c "kura-apps" "${CALLS}"
    [ "$output" -eq 0 ]
}

@test "smoke: a device that does not say whether it has the app is not taken for one without it" {
    DEAF=yes
    run smoke_app jellyfin
    [ "$status" -ne 0 ]
    output_has "the device did not say"
    run grep -c "kura-apps\|rm -rf" "${CALLS}"
    [ "$output" -eq 0 ]
}

@test "smoke: a page that never answers fails, and the app is still removed" {
    ANSWERS=no
    run smoke_app jellyfin
    [ "$status" -ne 0 ]
    output_has "FAILED  jellyfin: its page did not answer"
    run cat "${CALLS}"
    output_has "kura-apps remove jellyfin data"
}

@test "smoke: stopped half-way, the app being tried is taken off the device" {
    STAGE="${BATS_TEST_TMPDIR}/stage"
    CURRENT="jellyfin"
    ssh() { :; }
    clean_up
    run cat "${CALLS}"
    output_has "kura-apps remove jellyfin data"
    output_has "sudo rm -rf /srv/apps/jellyfin"
    output_has "rm -rf /tmp/smoke.x"
}

@test "smoke: a failed install leaves no folder behind" {
    FAIL="install"
    run smoke_app jellyfin
    [ "$status" -ne 0 ]
    output_has "FAILED  jellyfin: install"
    run cat "${CALLS}"
    output_has "sudo rm -rf /srv/apps/jellyfin"
}

@test "smoke: a failed update fails, and the app is still removed" {
    FAIL="update"
    run smoke_app jellyfin
    [ "$status" -ne 0 ]
    output_has "FAILED  jellyfin: update"
    run cat "${CALLS}"
    output_has "kura-apps remove jellyfin data"
}

@test "smoke: only an app of the catalog is tried" {
    run smoke_app "no-such-app"
    [ "$status" -ne 0 ]
    output_has "not in the catalog"
    run smoke_app 'x; reboot'
    [ "$status" -ne 0 ]
    [ ! -s "${CALLS}" ]
}

@test "smoke: the host is user@name or a name, nothing a shell would read" {
    run valid_host "admin@10.0.0.9"
    [ "$status" -eq 0 ]
    run valid_host "kura.local"
    [ "$status" -eq 0 ]
    run valid_host "-oProxyCommand=x"
    [ "$status" -ne 0 ]
    run valid_host 'a b'
    [ "$status" -ne 0 ]
}

@test "smoke: with no app named, every app of the catalog is tried" {
    run all_apps
    [ "${#lines[@]}" -ge 6 ]
    output_has "jellyfin"
}

@test "smoke: what goes to the device is the repo's script and templates" {
    local stage="${BATS_TEST_TMPDIR}/stage"
    stage_files "${stage}"
    [ -f "${stage}/catalog/jellyfin/compose.yaml" ]
    [ -f "${stage}/catalog/jellyfin/app.json" ]
    run grep -c "__BRAND__" "${stage}/kura-apps"
    [ "$output" -eq 0 ]
    # the script that ships, word for word: it finds what is beside it
    sed 's|__BRAND__|kura|g' "${APPS_SCRIPT}" | cmp - "${stage}/kura-apps"
    [ -f "${stage}/kura-apps-files" ]
}

@test "smoke: images the test pulled are taken off the device, the owner's stay" {
    IMAGES="aaa111"
    NOW="aaa111 bbb222 ccc333"
    run forget_images
    [ "$status" -eq 0 ]
    run cat "${CALLS}"
    output_has "sudo docker image rm bbb222 ccc333"
    ! output_has "rm aaa111"
}

@test "smoke: with no new image nothing is removed" {
    IMAGES="aaa111"
    NOW="aaa111"
    forget_images
    run grep -c "image rm" "${CALLS}"
    [ "$output" -eq 0 ]
}

@test "smoke: a device that cannot list its images is not taken for a clean one" {
    DEAF=yes
    run forget_images
    [ "$status" -ne 0 ]
}

@test "smoke: an app's images go as soon as it is done, not at the end of the run" {
    NOW="bbb222"
    smoke_app jellyfin
    grep -q "sudo docker image rm bbb222" "${CALLS}"
}

@test "smoke: an error page is not an answer, a redirect or a sign-in is" {
    ANSWERS=400
    run answers 8096
    [ "$status" -ne 0 ]
    ANSWERS=502
    run answers 8096
    [ "$status" -ne 0 ]
    ANSWERS=302
    run answers 8096
    [ "$status" -eq 0 ]
    ANSWERS=401
    run answers 8096
    [ "$status" -eq 0 ]
}
