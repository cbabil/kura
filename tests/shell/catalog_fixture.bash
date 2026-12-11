#!/bin/bash
# tests/shell/catalog_fixture.bash — a sound App Catalog template for the
# rules to be broken on (catalog-templates.bats, catalog-templates-yaml.bats).

# sound_app: an app with a database and a password Kura makes, in ${GOOD}
sound_app() {
    GOOD="${BATS_TEST_TMPDIR}/notes"
    mkdir -p "${GOOD}"
    cat > "${GOOD}/app.json" <<'JSON'
{"id": "notes", "name": "Notes", "version": "2.1.0", "port": 5230, "fixedPorts": [1883], "shared": [],
 "homepage": "https://example.org", "category": "tools", "memoryMb": 512, "secrets": ["DB"]}
JSON
    cat > "${GOOD}/compose.yaml" <<'YAML'
# Notes, with its database.
services:
  notes:
    image: example/notes:2.1.0
    container_name: notes
    restart: unless-stopped
    security_opt:
      - no-new-privileges:true
    depends_on:
      - notes-db
    environment:
      TZ: ${KURA_TZ}
      DB_PASSWORD: ${KURA_SECRET_DB}
    ports:
      - "${KURA_PORT}:5230/tcp"
      - "1883:1883/tcp"
    volumes:
      - ${KURA_DATA}/notes:/var/opt/notes
  notes-db:
    image: postgres:17.2-alpine
    container_name: notes-db
    restart: unless-stopped
    security_opt:
      - no-new-privileges:true
    environment:
      POSTGRES_PASSWORD: ${KURA_SECRET_DB}
    volumes:
      - ${KURA_DATA}/db:/var/lib/postgresql/data
YAML
}

# broken <sed expression>: the sound app with one thing changed, checked
broken() {
    sed -i.bak -e "$1" "${GOOD}/compose.yaml"
    run template_ok "${GOOD}"
    [ "$status" -ne 0 ]
}

# added <lines...>: the sound app with them at the end of its file, checked
added() {
    printf '%s\n' "$@" >> "${GOOD}/compose.yaml"
    run template_ok "${GOOD}"
    [ "$status" -ne 0 ]
}
