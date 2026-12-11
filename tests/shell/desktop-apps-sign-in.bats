#!/usr/bin/env bats
# tests/shell/desktop-apps-sign-in.bats — the mark kura-apps leaves when an
# app started on no data, and so with the first password Kura made
# (packages/os-desktop/src/os-apps-files, ADR-043).

setup() {
    load test_helper
    load apps_setup
    apps_setup
}

# with_secrets <names as JSON>: a "notes" app in the catalog whose facts name them
with_secrets() {
    mkdir -p "${ROOT}/usr/lib/kura/catalog/notes"
    echo "services:" > "${ROOT}/usr/lib/kura/catalog/notes/compose.yaml"
    echo "{\"id\":\"notes\",\"version\":\"2.1.0\",\"port\":5230,\"fixedPorts\":[],\"shared\":[],\"secrets\":$1}" \
        > "${ROOT}/usr/lib/kura/catalog/notes/app.json"
}

with_sign_in() {
    with_secrets '["ADMIN"]'
    jq '.signIn = {"user": "admin", "secret": "ADMIN"}' "${ROOT}/usr/lib/kura/catalog/notes/app.json" > "${BATS_TEST_TMPDIR}/facts"
    mv "${BATS_TEST_TMPDIR}/facts" "${ROOT}/usr/lib/kura/catalog/notes/app.json"
}

MARK="srv/apps/notes/first-sign-in"

@test "sign-in: an app installed on no data is marked as started with Kura's password" {
    with_sign_in
    main install notes 5230
    [ -f "${ROOT}/${MARK}" ]
    [ "$(file_mode "${ROOT}/${MARK}")" = "600" ]
    # It stays with the data: taken off and installed again, the password still holds
    main remove notes
    main install notes 5230
    [ -f "${ROOT}/${MARK}" ]
    main remove notes data
    [ ! -e "${ROOT}/srv/apps/notes" ]
}

@test "sign-in: an app installed over data it already had is not marked" {
    with_sign_in
    mkdir -p "${ROOT}/srv/apps/notes/data/db"
    echo "rows" > "${ROOT}/srv/apps/notes/data/db/notes.db"
    main install notes 5230
    [ ! -e "${ROOT}/${MARK}" ]
}

@test "sign-in: an update never marks an app that was installed before" {
    with_secrets '[]'
    main install notes 5230
    with_sign_in
    main update notes
    [ ! -e "${ROOT}/${MARK}" ]
    # ...and the secret is still made, so the compose file has its value
    grep -q "^KURA_SECRET_ADMIN=" "${ROOT}/srv/apps/notes/secrets.env"
}

@test "sign-in: an app without one, or an install that fails, is not marked" {
    main install jellyfin 8096
    [ ! -e "${ROOT}/srv/apps/jellyfin/first-sign-in" ]
    with_sign_in
    FAIL="up --detach"
    run main install notes 5230
    [ "$status" -ne 0 ]
    [ ! -e "${ROOT}/${MARK}" ]
}

@test "sign-in: one that names a secret the app does not have is refused" {
    with_sign_in
    jq '.signIn.secret = "OTHER"' "${ROOT}/usr/lib/kura/catalog/notes/app.json" > "${BATS_TEST_TMPDIR}/facts"
    mv "${BATS_TEST_TMPDIR}/facts" "${ROOT}/usr/lib/kura/catalog/notes/app.json"
    run main install notes 5230
    [ "$status" -ne 0 ]
    output_has "not a sign-in"
    [ ! -e "${ROOT}/srv/apps/notes" ]
}

@test "sign-in: data kept on another disk through a link counts as data" {
    with_sign_in
    mkdir -p "${ROOT}/srv/apps/notes" "${BATS_TEST_TMPDIR}/disk"
    echo "rows" > "${BATS_TEST_TMPDIR}/disk/notes.db"
    ln -s "${BATS_TEST_TMPDIR}/disk" "${ROOT}/srv/apps/notes/data"
    main install notes 5230
    [ ! -e "${ROOT}/${MARK}" ]
}

@test "sign-in: a mark does not outlive the password it stands for" {
    with_sign_in
    main install notes 5230
    echo "rows" > "${ROOT}/srv/apps/notes/data/notes.db"
    main remove notes
    # The passwords are lost: the next install makes new ones the data never saw
    rm "${ROOT}/srv/apps/notes/secrets.env"
    main install notes 5230
    [ ! -e "${ROOT}/${MARK}" ]
}
