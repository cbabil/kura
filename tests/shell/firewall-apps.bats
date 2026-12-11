#!/usr/bin/env bats
# tests/shell/firewall-apps.bats — the ports of HTTPS for apps (ADR-045) in
# lib/firewall.sh's rule builder: open to the home network, over IPv4.

setup() {
    load test_helper
    load_security_lib "common"
    load_security_lib "firewall"
}

NETS_4="10.0.0.0/8 172.16.0.0/12 192.168.0.0/16 169.254.0.0/16"

@test "_build_iptables_rules: the apps' HTTPS ports are open to local IPv4 networks only" {
    run _build_iptables_rules 4 true
    [ "$status" -eq 0 ]
    for net in ${NETS_4}; do
        grep -qxF -- "-A INPUT -p tcp --dport 30443:30542 -s ${net} -j ACCEPT" <<< "$output"
    done
    [ "$(grep -c -- "--dport 30443:30542 " <<< "$output")" -eq 4 ]
}

@test "_build_iptables_rules: not without the desktop, and not over IPv6, where the proxy does not listen" {
    run _build_iptables_rules 4 false
    run grep -F -- "30443" <<< "$output"
    [ "$status" -ne 0 ]
    run _build_iptables_rules 6 true
    run grep -F -- "30443" <<< "$output"
    [ "$status" -ne 0 ]
}

@test "the range is the one kura-apps gives ports from" {
    local files="${BATS_TEST_DIRNAME}/../../packages/os-desktop/src/os-apps-files"
    grep -qx 'TLS_FIRST=30443' "${files}"
    grep -qx 'TLS_LAST=30542' "${files}"
    grep -qx 'APPS_TLS_PORTS="30443:30542"' "${BATS_TEST_DIRNAME}/../../packages/os-security/src/lib/firewall.sh"
}
