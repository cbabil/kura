#!/usr/bin/env bats
# tests/shell/catalog-templates.bats — the App Catalog's templates
# (packages/os-desktop/catalog/) keep to the rules of ADR-032 and ADR-042:
# pinned images, nothing of the host, only the app's own data folder, the
# chosen port and the ports its facts name, and passwords Kura makes.

REPO_ROOT="${BATS_TEST_DIRNAME}/../.."
CATALOG="${REPO_ROOT}/packages/os-desktop/catalog"

setup() {
    load test_helper
    load catalog_rules
    load catalog_fixture
    sound_app
}

@test "templates: every app of the catalog keeps to the rules" {
    local dir
    for dir in "${CATALOG}"/*/; do
        template_ok "${dir}"
    done
    [ "$(find "${CATALOG}" -mindepth 1 -maxdepth 1 -type d | wc -l)" -ge 6 ]
}

@test "templates: no two apps ask for the same port" {
    local ports
    ports="$(jq -r '.port, .fixedPorts[]' "${CATALOG}"/*/app.json | sort)"
    [ -z "$(uniq -d <<< "${ports}")" ]
}

@test "templates: an app with a database and a password Kura makes is sound" {
    run template_ok "${GOOD}"
    [ "$status" -eq 0 ]
    [ "$(compose_json "${GOOD}/compose.yaml" | jq -c '.services | keys_unsorted')" = '["notes","notes-db"]' ]
}

@test "templates: an image must be pinned, in every service" {
    broken 's|postgres:17.2-alpine|postgres:latest|'
    output_has "not pinned"
}

@test "templates: an image without a tag is refused" {
    broken 's|postgres:17.2-alpine|postgres|'
    output_has "not pinned"
}

@test "templates: the version shown is the main image's" {
    broken 's|example/notes:2.1.0|example/notes:2.2.0|'
    output_has "version shown"
}

@test "templates: only the main service publishes ports" {
    broken 's|      POSTGRES_PASSWORD: ${KURA_SECRET_DB}|      POSTGRES_PASSWORD: ${KURA_SECRET_DB}\
    ports:\
      - "5432:5432"|'
    output_has "publishes a port"
}

@test "templates: a published port that is not in the facts is refused" {
    broken 's|1883:1883|1884:1884|'
    output_has "port 1884 is not in its facts"
}

@test "templates: a port bound another way is refused" {
    broken 's|      - "1883:1883/tcp"|      - 127.0.0.1:1883:1883|'
    output_has "port"
}

@test "templates: only the app's own data folder is mounted" {
    broken 's|${KURA_DATA}/db:/var/lib/postgresql/data|/etc:/host|'
    output_has "mount /etc:/host"
}

@test "templates: a folder above the data folder is refused" {
    broken 's|${KURA_DATA}/db:|${KURA_DATA}/../../etc:|'
    output_has "mount"
}

@test "templates: nothing gives a container the host" {
    broken 's|    container_name: notes-db|    container_name: notes-db\
    privileged: true|'
    output_has "notes-db says privileged, which a template may not"
}

@test "templates: the Docker socket is never mounted" {
    broken 's|${KURA_DATA}/db:/var/lib/postgresql/data|/var/run/docker.sock:/var/run/docker.sock|'
    output_has "mount /var/run/docker.sock"
}

@test "templates: every service restarts by itself" {
    broken 's|    restart: unless-stopped|    restart: "no"|'
    output_has "does not restart"
}

@test "templates: every service keeps no-new-privileges" {
    broken 's|      - no-new-privileges:true|      - label:disable|'
    output_has "may gain privileges"
}

@test "templates: a second service is named after the app" {
    broken 's|notes-db|database|g'
    output_has "is not notes or notes-<role>"
}

@test "templates: only Kura's values are taken from the environment" {
    broken 's|TZ: ${KURA_TZ}|TZ: ${HOME}|'
    output_has "variable HOME"
}

@test "templates: a password the facts do not name is refused, and one named but unused too" {
    broken 's|DB_PASSWORD: ${KURA_SECRET_DB}|DB_PASSWORD: ${KURA_SECRET_OTHER}|'
    output_has "secrets"
    jq '.secrets = ["DB", "SPARE"]' "${GOOD}/app.json" > "${GOOD}/app.json.new" && mv "${GOOD}/app.json.new" "${GOOD}/app.json"
    cp "${GOOD}/compose.yaml.bak" "${GOOD}/compose.yaml"
    run template_ok "${GOOD}"
    [ "$status" -ne 0 ]
    output_has "secrets"
}

@test "templates: named volumes and networks of its own are refused" {
    printf 'volumes:\n  data:\n' >> "${GOOD}/compose.yaml"
    run template_ok "${GOOD}"
    [ "$status" -ne 0 ]
    output_has "more than services"
}

@test "templates: an app of a kind Kura does not know is refused" {
    jq '.category = "games"' "${GOOD}/app.json" > "${GOOD}/a" && mv "${GOOD}/a" "${GOOD}/app.json"
    run template_ok "${GOOD}"
    [ "$status" -ne 0 ]
    output_has "bad facts"
}

@test "templates: no port of an app is one Kura keeps for HTTPS (ADR-045)" {
    jq '.fixedPorts = [30500]' "${GOOD}/app.json" > "${GOOD}/a" && mv "${GOOD}/a" "${GOOD}/app.json"
    run template_ok "${GOOD}"
    [ "$status" -ne 0 ]
    jq '.fixedPorts = [] | .port = 30443' "${GOOD}/app.json" > "${GOOD}/a" && mv "${GOOD}/a" "${GOOD}/app.json"
    run template_ok "${GOOD}"
    [ "$status" -ne 0 ]
}

@test "templates: https is yes or no, nothing else (ADR-045)" {
    jq '.https = true' "${GOOD}/app.json" > "${GOOD}/a" && mv "${GOOD}/a" "${GOOD}/app.json"
    template_ok "${GOOD}"
    jq '.https = "yes"' "${GOOD}/app.json" > "${GOOD}/a" && mv "${GOOD}/a" "${GOOD}/app.json"
    run template_ok "${GOOD}"
    [ "$status" -ne 0 ]
    output_has "bad facts"
}

@test "templates: an app for HTTPS only keeps its own port off the network (ADR-045)" {
    # Said in the facts, its port must be bound to the device itself
    jq '.https = true | .httpsOnly = true' "${GOOD}/app.json" > "${GOOD}/a" && mv "${GOOD}/a" "${GOOD}/app.json"
    run template_ok "${GOOD}"
    [ "$status" -ne 0 ]
    output_has "the chosen port is not published once"
    sed -i.bak 's|"\${KURA_PORT}:|"127.0.0.1:${KURA_PORT}:|' "${GOOD}/compose.yaml" && rm "${GOOD}/compose.yaml.bak"
    template_ok "${GOOD}"
    # Not said, a port bound that way is refused: the card would link to a page nobody reaches
    jq 'del(.httpsOnly)' "${GOOD}/app.json" > "${GOOD}/a" && mv "${GOOD}/a" "${GOOD}/app.json"
    run template_ok "${GOOD}"
    [ "$status" -ne 0 ]
}

@test "templates: HTTPS only needs HTTPS (ADR-045)" {
    jq '.httpsOnly = true' "${GOOD}/app.json" > "${GOOD}/a" && mv "${GOOD}/a" "${GOOD}/app.json"
    run template_ok "${GOOD}"
    [ "$status" -ne 0 ]
    output_has "bad facts"
}

# ---- a first sign-in Kura makes (ADR-043) ----

# facts <jq expression>: the sound app's facts changed that way
facts() { jq "$1" "${GOOD}/app.json" > "${GOOD}/a" && mv "${GOOD}/a" "${GOOD}/app.json"; }

@test "templates: a first sign-in names a user and one of the app's secrets" {
    facts '.signIn = {"user": "admin", "secret": "DB"}'
    run template_ok "${GOOD}"
    [ "$status" -eq 0 ]
}

@test "templates: a first sign-in with a secret the app does not have, or a strange user, is refused" {
    facts '.signIn = {"user": "admin", "secret": "ADMIN"}'
    run template_ok "${GOOD}"
    [ "$status" -ne 0 ]
    output_has "bad facts"
    facts '.signIn = {"user": "<b>admin</b>", "secret": "DB"}'
    run template_ok "${GOOD}"
    [ "$status" -ne 0 ]
    facts '.signIn = {"user": "admin", "secret": "DB", "password": "admin"}'
    run template_ok "${GOOD}"
    [ "$status" -ne 0 ]
}
