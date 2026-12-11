#!/usr/bin/env bats
# tests/shell/catalog-templates-yaml.bats — the App Catalog's rules read a
# template as the data it is: the same thing written another way (a quoted
# key, a list on one line, another indent, a second document) is refused
# like the plain spelling.

REPO_ROOT="${BATS_TEST_DIRNAME}/../.."

setup() {
    load test_helper
    load catalog_rules
    load catalog_fixture
    sound_app
}

@test "templates: a service written on one line is checked like any other" {
    added '  notes-x: {image: "evil/img:latest", ports: ["22222:22"], volumes: ["/:/host"], "privileged": true}'
    output_has "notes-x says privileged"
}

@test "templates: a second security option is refused" {
    broken 's|      - no-new-privileges:true|      - no-new-privileges:true\
      - seccomp:unconfined|'
    output_has "may gain privileges"
}

@test "templates: a list at its key's indent is read as the list it is" {
    added '    ports:' '    - "5432:5432"'
    output_has "notes-db publishes a port"
}

@test "templates: a quoted key is the key it names" {
    broken 's|    container_name: notes-db|    container_name: notes-db\
    "cap_add": [ALL]|'
    output_has "notes-db says cap_add"
}

@test "templates: ports on one line are checked one by one" {
    broken 's|      - "1883:1883/tcp"|      - "0.0.0.0:445:445"|'
    output_has "port 0.0.0.0:445:445"
    cp "${GOOD}/compose.yaml.bak" "${GOOD}/compose.yaml"
    broken '/^      - "/d
s|^    ports:$|    ports: ["${KURA_PORT}:5230/tcp", "22:22"]|'
    output_has "port 22 is not in its facts"
}

@test "templates: a quoted key at the top is refused" {
    added '"volumes": {hostroot: {driver_opts: {type: none, o: bind, device: /}}}'
    output_has "more than services"
}

@test "templates: only the keys a template needs are allowed" {
    local key
    for key in 'user: "0:0"' 'cgroup: host' 'uts: host' 'sysctls: [a=b]' 'group_add: [0]' 'network_mode: host' 'devices: [/dev/sda]'; do
        cp "${GOOD}/compose.yaml" "${GOOD}/sound"
        broken "s|    container_name: notes-db|    container_name: notes-db"$'\\\n'"    ${key}|"
        output_has "notes-db says ${key%%:*}"
        cp "${GOOD}/sound" "${GOOD}/compose.yaml"
    done
}

@test "templates: anchors are refused" {
    broken 's|^    environment:$|    environment: \&env|
s|^      POSTGRES_PASSWORD: .*|      <<: *env|'
    output_has "not plain YAML"
}

@test "templates: an app that runs as a user keeps its folders in its main service" {
    jq '.dataOwner = 1000' "${GOOD}/app.json" > "${GOOD}/a" && mv "${GOOD}/a" "${GOOD}/app.json"
    run template_ok "${GOOD}"
    [ "$status" -ne 0 ]
    output_has "would be given to the app's user"
}

@test "templates: the kinds of app are the ones the interface knows" {
    local known
    known="$(sed -n "s/^export const CATEGORIES = \[\(.*\)\] as const.*/\1/p" "${REPO_ROOT}/desktop/web/src/api/catalogTypes.ts" | tr "'" '"')"
    [ "${known}" = "${CATEGORIES}" ]
}

@test "templates: a second document in the file is refused" {
    added '---' 'services:' '  notes:' '    volumes: ["/:/host"]'
    output_has "not plain YAML"
}
