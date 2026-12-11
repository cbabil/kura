#!/usr/bin/env bats
# tests/shell/catalog-https-apps.bats — the apps that are in the catalog
# because Kura gives apps HTTPS (ADR-045): Vaultwarden and Nextcloud, and
# Paperless-ngx, which had to be told it sits behind a proxy.

CATALOG="${BATS_TEST_DIRNAME}/../../packages/os-desktop/catalog"

fact() { jq -r "$2" "${CATALOG}/$1/app.json"; }

@test "vaultwarden and nextcloud are in the catalog, behind the proxy" {
    [ "$(fact vaultwarden .https)" = "true" ]
    [ "$(fact nextcloud .https)" = "true" ]
    [ "$(fact nextcloud .category)" = "files" ]
}

@test "nextcloud starts with an administrator Kura made, not a setup page anyone can fill" {
    [ "$(fact nextcloud .signIn.user)" = "admin" ]
    [ "$(fact nextcloud .signIn.secret)" = "ADMIN" ]
    grep -q 'NEXTCLOUD_ADMIN_PASSWORD: ${KURA_SECRET_ADMIN}' "${CATALOG}/nextcloud/compose.yaml"
}

@test "nextcloud answers by the device's names and home addresses, and believes the proxy about HTTPS" {
    local file="${CATALOG}/nextcloud/compose.yaml"
    grep -q 'NEXTCLOUD_TRUSTED_DOMAINS: .*\*\.local' "${file}"
    grep -q 'TRUSTED_PROXIES: ' "${file}"
    # not every name there is: a page elsewhere must not reach it under its own
    ! grep -qE 'NEXTCLOUD_TRUSTED_DOMAINS: "?\*"?$' "${file}"
}

@test "paperless-ngx is told how a request came, so sign-in works over HTTPS" {
    [ "$(fact paperless-ngx .https)" = "true" ]
    grep -q 'PAPERLESS_PROXY_SSL_HEADER: ' "${CATALOG}/paperless-ngx/compose.yaml"
}

@test "vaultwarden takes no account from whoever finds it: the owner invites people at its admin page" {
    local file="${CATALOG}/vaultwarden/compose.yaml"
    grep -q 'SIGNUPS_ALLOWED: "false"' "${file}"
    grep -q 'INVITATIONS_ALLOWED: "true"' "${file}"
    # the admin page opens with a password Kura made, shown as a first sign-in (ADR-043)
    grep -q 'ADMIN_TOKEN: ${KURA_SECRET_ADMIN}' "${file}"
    [ "$(fact vaultwarden .signIn.secret)" = "ADMIN" ]
}

@test "vaultwarden is reached over HTTPS only: its vault needs it, and its admin password must not travel in the clear" {
    [ "$(fact vaultwarden .httpsOnly)" = "true" ]
    grep -q '"127.0.0.1:${KURA_PORT}:80/tcp"' "${CATALOG}/vaultwarden/compose.yaml"
}
