#!/usr/bin/env bats
# tests/shell/desktop-apps-files.bats — what kura-apps writes for an app
# beyond its compose file (packages/os-desktop/src/os-apps-files, ADR-042):
# the passwords Kura makes, and the folders of an app that does not run as
# root.

setup() {
    load test_helper
    load apps_setup
    apps_setup
}

# ---- passwords Kura makes (ADR-042) ----

# with_secrets <names as JSON>: a "notes" app in the catalog whose facts name them
with_secrets() {
    mkdir -p "${ROOT}/usr/lib/kura/catalog/notes"
    echo "services:" > "${ROOT}/usr/lib/kura/catalog/notes/compose.yaml"
    echo "{\"id\":\"notes\",\"version\":\"2.1.0\",\"port\":5230,\"fixedPorts\":[],\"shared\":[],\"secrets\":$1}" \
        > "${ROOT}/usr/lib/kura/catalog/notes/app.json"
}

secrets_of() { cat "${ROOT}/srv/apps/$1/secrets.env"; }

@test "secrets: install makes a password for each name, for root only, and hands it to compose" {
    with_secrets '["DB", "APP_KEY"]'
    run main install notes 5230
    [ "$status" -eq 0 ]
    case "$output" in *KURA_SECRET*) false ;; esac   # a password is never printed
    run secrets_of notes
    [ "${#lines[@]}" -eq 2 ]
    matches "${lines[0]}" "KURA_SECRET_DB=????????????????????????????????*"
    [[ "${lines[0]#*=}" =~ ^[0-9a-f]{48}$ ]]
    [ "${lines[0]#*=}" != "${lines[1]#*=}" ]
    [ "$(file_mode "${ROOT}/srv/apps/notes/secrets.env")" = "600" ]
    grep -q "docker compose .* --env-file ${ROOT}/srv/apps/notes/.env --env-file ${ROOT}/srv/apps/notes/secrets.env up --detach" "${CALLS}"
}

@test "secrets: an app that names none gets no file, and compose is not handed one" {
    main install jellyfin 8096
    [ ! -e "${ROOT}/srv/apps/jellyfin/secrets.env" ]
    run grep -c "secrets.env" "${CALLS}"
    [ "$output" -eq 0 ]
}

@test "secrets: they stay with the data, so a reinstalled app still opens its database" {
    with_secrets '["DB"]'
    main install notes 5230
    local first
    first="$(secrets_of notes)"
    main remove notes
    [ "$(secrets_of notes)" = "${first}" ]
    main install notes 5230
    [ "$(secrets_of notes)" = "${first}" ]
    main remove notes data
    [ ! -e "${ROOT}/srv/apps/notes" ]
}

@test "secrets: an update makes the ones a new version adds and keeps the others" {
    with_secrets '["DB"]'
    main install notes 5230
    local first
    first="$(secrets_of notes)"
    with_secrets '["DB", "MAIL"]'
    main update notes
    run secrets_of notes
    [ "${lines[0]}" = "${first}" ]
    matches "${lines[1]}" "KURA_SECRET_MAIL=*"
}

@test "secrets: a name that is not one is refused" {
    with_secrets '["db; reboot"]'
    run main install notes 5230
    [ "$status" -ne 0 ]
    output_has "not a secret's name"
    [ ! -e "${ROOT}/srv/apps/notes" ]
}

# ---- apps that do not run as root ----

# owned_by <owner as JSON>: the "notes" app, mounting two folders, running as that user
owned_by() {
    with_secrets '[]'
    jq ".dataOwner = $1" "${ROOT}/usr/lib/kura/catalog/notes/app.json" > "${BATS_TEST_TMPDIR}/facts"
    mv "${BATS_TEST_TMPDIR}/facts" "${ROOT}/usr/lib/kura/catalog/notes/app.json"
    printf '%s\n' 'services:' '      - ${KURA_DATA}/files:/files' '      - ${KURA_DATA}/db:/var/db:ro' \
        > "${ROOT}/usr/lib/kura/catalog/notes/compose.yaml"
}

@test "folders: an app that runs as a user gets the folders it mounts, as that user's" {
    owned_by 1000
    main install notes 5230
    [ -d "${ROOT}/srv/apps/notes/data/files" ]
    [ -d "${ROOT}/srv/apps/notes/data/db" ]
    grep -qx "chown 1000:1000 ${ROOT}/srv/apps/notes/data/files" "${CALLS}"
    # Installed again over its data, the folders are left as they are
    main remove notes
    : > "${CALLS}"
    main install notes 5230
    run grep -c "^chown" "${CALLS}"
    [ "$output" -eq 0 ]
}

@test "folders: an app that runs as root gets none made for it" {
    main install jellyfin 8096
    run grep -c "^chown" "${CALLS}"
    [ "$output" -eq 0 ]
}

@test "folders: a user that is not a number is refused" {
    owned_by '"0; reboot"'
    run main install notes 5230
    [ "$status" -ne 0 ]
    output_has "not a user's number"
    [ ! -e "${ROOT}/srv/apps/notes" ]
}

@test "folders: an update makes the folders a new version mounts" {
    owned_by 1000
    main install notes 5230
    printf '%s\n' '      - ${KURA_DATA}/plugins:/plugins' >> "${ROOT}/usr/lib/kura/catalog/notes/compose.yaml"
    main update notes
    grep -qx "chown 1000:1000 ${ROOT}/srv/apps/notes/data/plugins" "${CALLS}"
}

@test "folders: an update leaves the permissions an owner gave a folder" {
    main install jellyfin 8096
    # g-s by name: on Linux neither a number nor "g=" takes a folder's
    # set-group-ID bit away (tried on a device)
    chmod u=rwx,go=,g-s "${ROOT}/srv/apps/jellyfin/data" "${ROOT}/srv/apps/jellyfin/data/media"
    main update jellyfin
    [ "$(file_mode "${ROOT}/srv/apps/jellyfin/data")" = "700" ]
    [ "$(file_mode "${ROOT}/srv/apps/jellyfin/data/media")" = "700" ]
}

# ---- what the facts and the files may hold ----

@test "facts: a version that is not one is refused before anything is written" {
    with_secrets '[]'
    jq '.version = "1.0\nKURA_DATA=/etc"' "${ROOT}/usr/lib/kura/catalog/notes/app.json" > "${BATS_TEST_TMPDIR}/facts"
    mv "${BATS_TEST_TMPDIR}/facts" "${ROOT}/usr/lib/kura/catalog/notes/app.json"
    run main install notes 5230
    [ "$status" -ne 0 ]
    output_has "not a version"
    [ ! -e "${ROOT}/srv/apps/notes" ]
}

@test "secrets: a secrets.env with a line Kura did not write is refused, and its mode is put right" {
    with_secrets '["DB"]'
    main install notes 5230
    main remove notes
    chmod 0644 "${ROOT}/srv/apps/notes/secrets.env"
    main install notes 5230
    [ "$(file_mode "${ROOT}/srv/apps/notes/secrets.env")" = "600" ]
    main remove notes
    echo "KURA_DATA=/etc" >> "${ROOT}/srv/apps/notes/secrets.env"
    run main install notes 5230
    [ "$status" -ne 0 ]
    output_has "holds what Kura did not write"
}

@test "install: stopped half-way, the app is not left half-installed" {
    with_secrets '[]'
    docker() {
        log_call docker "$@"
        case "$*" in *" pull") kill -TERM "${BASHPID}"; return 1 ;; esac
    }
    run main install notes 5230
    [ "$status" -eq 1 ]
    output_has "the app did not start"
    [ ! -e "${ROOT}/srv/apps/notes/compose.yaml" ]
}
