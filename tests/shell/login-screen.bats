#!/usr/bin/env bats
# tests/shell/login-screen.bats — the console login screen, layout B
# (ADR-019): the big KURA logo, kicker and tagline on the left, a panel on the
# right with host, address, how to connect, system, uptime and disk, the
# services and the outcome of the imager's setup. kura-issue renders it at
# boot and every minute; agetty fills host, address and date.

REPO_ROOT="${BATS_TEST_DIRNAME}/../.."
TAGLINE="The lightweight OS for your home server."

setup() {
    load test_helper
    # widths are counted in characters, as kura-issue sets it on the device
    export LC_ALL=C.UTF-8
    # shellcheck disable=SC1091
    source "${REPO_ROOT}/scripts/common/issue.sh"
    LOGIN_USER="chris"
    LOGIN_VERSION="Kura 0.4.2"
    LOGIN_UPTIME="3 min · disk 3% used"
    LOGIN_SERVICES="docker:active ssh:active network:active"
    LOGIN_SETUP="applied"
    LOGIN_COLS=120
}


@test "layout B: logo and the panel on the same lines when the console is wide" {
    run kura_issue
    [ "$status" -eq 0 ]
    matches "$output" "*██   ██ ██    ██ ██████   █████*┌──*"
    output_has "T H E   S T O R E H O U S E"
    output_has "The lightweight OS"
    output_has "for your home server."
}

@test "layout B: host, address and date filled in by agetty, connect with the login user" {
    run kura_issue
    output_has '\n'
    output_has '\4'
    output_has 'ssh chris@\4'
    output_has '\d · \t'
    output_has 'Kura 0.4.2 · \S{PRETTY_NAME} · \m'
    output_has "3 min · disk 3% used"
}

@test "services: a green dot when running, red when not" {
    LOGIN_SERVICES="docker:active ssh:failed"
    run kura_issue
    output_has "${ISSUE_GREEN}•${ISSUE_TEXT} docker"
    output_has "${ISSUE_RED}•${ISSUE_TEXT} ssh"
}

@test "setup: says it was applied, or why it was ignored" {
    run kura_issue
    output_has "${ISSUE_GREEN}•${ISSUE_TEXT} setup applied"
    LOGIN_SETUP="ignored: invalid user name (taken by a system account or group)"
    run kura_issue
    output_has "${ISSUE_AMBER}▲ setup ignored"
    output_has "${ISSUE_AMBER}invalid user name (taken by a system account or group)"
    LOGIN_SETUP=""
    run kura_issue
    ! output_has "setup"
}

@test "narrow console: the panel goes under the logo" {
    LOGIN_COLS=80
    run kura_issue
    ! matches "$output" "*█████*┌──*"
    output_has "┌──"
}

@test "only characters the console font can draw" {
    LOGIN_SETUP="ignored: x"
    run kura_issue
    [ -z "$(printf '%s' "$output" | perl -CS -ne 'print for /[^\x00-\x7F\x{2588}\x{2580}\x{2584}\x{2500}\x{2502}\x{250C}\x{2510}\x{2514}\x{2518}\x{00B7}\x{2022}\x{25B2}]/g')" ]
    LOGIN_COLS=240 LOGIN_HOST=nuc LOGIN_ADDRESS=10.0.5.98 LOGIN_SYSTEM="Debian GNU/Linux 13 (trixie) · x86_64"
    run kura_issue
    [ -z "$(printf '%s' "$output" | perl -CS -ne 'print for /[^\x00-\x7F\x{2588}\x{2580}\x{2584}\x{2500}\x{2502}\x{250C}\x{2510}\x{2514}\x{2518}\x{00B7}\x{2022}\x{25B2}]/g')" ]
}

@test "without runtime facts (build time): agetty's own system line, no services" {
    unset LOGIN_VERSION LOGIN_UPTIME LOGIN_SERVICES LOGIN_SETUP LOGIN_USER
    run kura_issue
    output_has '\S{PRETTY_NAME} · \m'
    output_has 'ssh <user>@\4'
    ! output_has "•"
}

# ---- kura-issue: gathers the facts at runtime ----

kura_issue_env() {
    local dir="${BATS_TEST_TMPDIR}"
    printf 'BRAND_NAME="Kura"\nBRAND_VERSION="0.4.2"\nBRAND_COLOR="#9146FF"\n' > "${dir}/brand.env"
    printf 'BRAND_TAGLINE=%q\n' "${TAGLINE}" >> "${dir}/brand.env"
    printf '200.5 100.0\n' > "${dir}/uptime"
    printf 'chris:x:1000:1000::/home/chris:/bin/bash\n' > "${dir}/passwd"
    export KURA_BRAND_ENV="${dir}/brand.env"
    export KURA_UPTIME="${dir}/uptime" KURA_PASSWD="${dir}/passwd"
    export KURA_SETUP_STATUS="${dir}/setup-status" KURA_ISSUE="${dir}/issue"
    export LOGIN_COLS=120
    # one call for every service, one state per line in order
    systemctl() { printf 'active\ninactive\nactive\n'; }
    timeout() { shift; "$@"; }
    df() { printf 'Use%%\n 3%%\n'; }
    agetty() { echo "agetty $*" >> "${BATS_TEST_TMPDIR}/calls"; }
    export -f systemctl timeout df agetty
}

@test "kura-issue: writes the screen with this device's facts, then redraws waiting prompts" {
    kura_issue_env
    echo "applied" > "${KURA_SETUP_STATUS}"
    run "${REPO_ROOT}/scripts/common/kura-issue"
    [ "$status" -eq 0 ]
    file_has "${KURA_ISSUE}" 'Kura 0.4.2 · '
    file_has "${KURA_ISSUE}" "3 min · disk 3% used"
    # the stubbed systemctl reports ssh inactive: a red dot
    file_has "${KURA_ISSUE}" "${ISSUE_RED}•${ISSUE_TEXT} ssh"
    file_has "${KURA_ISSUE}" "setup applied"
    file_has "${BATS_TEST_TMPDIR}/calls" "agetty --reload"
}

@test "kura-issue: the desktop goes by name only while the name is really answered" {
    kura_issue_env
    printf '%s\n' "$(printf 'AA:%.0s' {1..31})BB" > "${BATS_TEST_TMPDIR}/fp"
    export KURA_DESKTOP_FINGERPRINT="${BATS_TEST_TMPDIR}/fp"
    hostname() { echo attic; }
    # avahi runs (the stubbed systemctl says yes to everything), port closed
    iptables() { echo "-A INPUT -p tcp --dport 22 -j ACCEPT"; }
    export -f hostname iptables
    run "${REPO_ROOT}/scripts/common/kura-issue"
    [ "$status" -eq 0 ]
    run grep -F "https://attic.local" "${KURA_ISSUE}"
    [ "$status" -ne 0 ]
    iptables() { echo "-A INPUT -s 192.168.0.0/16 -p udp -m udp --dport 5353 -j ACCEPT"; }
    export -f iptables
    run "${REPO_ROOT}/scripts/common/kura-issue"
    file_has "${KURA_ISSUE}" "https://attic.local"
}

@test "one-time password: shown on the screen with what to do" {
    LOGIN_PASSWORD="abcd-efgh-jkmn"
    run kura_issue
    output_has "Password"
    output_has "abcd-efgh-jkmn"
    output_has "one-time"
}

@test "kura-issue: shows the one-time password until the owner has changed it" {
    kura_issue_env
    echo "abcd-efgh-jkmn" > "${BATS_TEST_TMPDIR}/otp"
    printf 'chris:$y$x:0:0:99999:7:::\n' > "${BATS_TEST_TMPDIR}/shadow"
    export KURA_ONE_TIME_PASSWORD="${BATS_TEST_TMPDIR}/otp" KURA_SHADOW="${BATS_TEST_TMPDIR}/shadow"
    run "${REPO_ROOT}/scripts/common/kura-issue"
    file_has "${KURA_ISSUE}" "abcd-efgh-jkmn"
    # changed at first login: the last-change day is no longer 0
    printf 'chris:$y$new:20400:0:99999:7:::\n' > "${BATS_TEST_TMPDIR}/shadow"
    run "${REPO_ROOT}/scripts/common/kura-issue"
    ! file_has "${KURA_ISSUE}" "abcd-efgh-jkmn"
    [ ! -e "${BATS_TEST_TMPDIR}/otp" ]
}

@test "kura-issue: an ignored setup shows its reason" {
    kura_issue_env
    echo "ignored: invalid user name (taken by a system account or group)" > "${KURA_SETUP_STATUS}"
    run "${REPO_ROOT}/scripts/common/kura-issue"
    file_has "${KURA_ISSUE}" "setup ignored"
    file_has "${KURA_ISSUE}" "invalid user name (taken by a system account or group)"
}

@test "kura-issue: an unchanged screen is not rewritten, and nothing is redrawn" {
    kura_issue_env
    run "${REPO_ROOT}/scripts/common/kura-issue"
    rm -f "${BATS_TEST_TMPDIR}/calls"
    touch -t 202001010000 "${KURA_ISSUE}"
    run "${REPO_ROOT}/scripts/common/kura-issue"
    [ "$status" -eq 0 ]
    [ ! -e "${BATS_TEST_TMPDIR}/calls" ]
    [ -z "$(find "${KURA_ISSUE}" -newermt 2021-01-01)" ]
}

@test "kura-issue: uptime in minutes for the first hour, then hours, then days" {
    kura_issue_env
    printf '7300.2 0\n' > "${KURA_UPTIME}"
    run "${REPO_ROOT}/scripts/common/kura-issue"
    file_has "${KURA_ISSUE}" "2 h · disk"
    printf '200000 0\n' > "${KURA_UPTIME}"
    run "${REPO_ROOT}/scripts/common/kura-issue"
    file_has "${KURA_ISSUE}" "2 days · disk"
}

# ---- installed in the image ----

@test "install_login_screen: script, unit and minute timer installed and enabled" {
    # shellcheck disable=SC1091
    source "${REPO_ROOT}/scripts/common/install-firstboot.sh"
    local rootfs="${BATS_TEST_TMPDIR}/rootfs"
    mkdir -p "${rootfs}"
    install_login_screen "${rootfs}" kura Kura "${REPO_ROOT}/scripts/common"
    [ -x "${rootfs}/usr/lib/kura/kura-issue" ]
    [ -f "${rootfs}/usr/lib/kura/issue.sh" ]
    file_has "${rootfs}/usr/lib/systemd/system/kura-issue.service" "ExecStart=/usr/lib/kura/kura-issue"
    # never behind a first boot that keeps retrying, never ahead of the prompt
    ! grep -q "kura-firstboot" "${rootfs}/usr/lib/systemd/system/kura-issue.service"
    ! grep -q "Before=getty" "${rootfs}/usr/lib/systemd/system/kura-issue.service"
    file_has "${rootfs}/usr/lib/systemd/system/kura-issue.service" "LogLevelMax=notice"
    file_has "${rootfs}/usr/lib/systemd/system/kura-issue.timer" "OnUnitActiveSec=1min"
    [ -L "${rootfs}/etc/systemd/system/multi-user.target.wants/kura-issue.service" ]
    [ -L "${rootfs}/etc/systemd/system/timers.target.wants/kura-issue.timer" ]
}

@test "console font: Terminus 16x32 in the set that has every character the screens draw" {
    file_has "${REPO_ROOT}/scripts/common/customize-rootfs.sh" 'FONTFACE="Terminus"'
    file_has "${REPO_ROOT}/scripts/common/customize-rootfs.sh" 'FONTSIZE="16x32"'
    # "Vietnamese" is console-setup's name for its widest Latin set; unlike Uni3
    # it has the half blocks the storehouse character is drawn with
    file_has "${REPO_ROOT}/scripts/common/customize-rootfs.sh" 'CODESET="Vietnamese"'
}

@test "console font: the package's cached setup is dropped, so the first boot applies Terminus" {
    # console-setup reuses /etc/console-setup/cached_* made at install, with the
    # default font, and would ignore /etc/default/console-setup
    file_has "${REPO_ROOT}/scripts/common/customize-rootfs.sh" 'rm -f "${ROOTFS}"/etc/console-setup/cached_*'
}

@test "with no user name (the image's own screen), the connect line says <user>" {
    LOGIN_USER=""
    run kura_issue
    output_has 'ssh <user>@\4'
}

@test "layout B: the panel's edge is in the same column on every line, and nothing passes 120 columns" {
    LOGIN_SETUP="ignored: invalid user name (taken by a system account or group)"
    run kura_issue
    # printed lines without colour escapes, measured in characters
    local plain
    plain=$(printf '%s\n' "$output" | sed $'s/\033\\[[0-9;]*m//g; s/\033\\][P][0-9A-F][0-9a-f]\\{6\\}//g')
    [ "$(printf '%s\n' "${plain}" | perl -CS -Mutf8 -ne 'print index($_, "│"), "\n" if /│/' | sort -u | wc -l | tr -d ' ')" = 1 ]
    [ "$(printf '%s\n' "${plain}" | perl -CS -ne 'print "$.\n" if length($_) - 1 > 120')" = "" ]
    output_has "▲ setup ignored"
}

# ---- Kura Desktop (ADR-023): where to open it, and how to trust it ----

FP="4F:9A:3B:10:22:33:44:55:66:77:88:99:AA:BB:CC:DD:EE:FF:00:11:22:33:44:55:66:77:88:99:7E:C2:18:05"

@test "desktop: its address and a short certificate fingerprint, when installed" {
    LOGIN_DESKTOP_FP="${FP}"
    run kura_issue
    output_has 'https://\4'
    output_has "SHA-256 4F:9A:3B:10 .. 7E:C2:18:05"
    LOGIN_DESKTOP_FP=""
    run kura_issue
    ! output_has "https://"
}

@test "desktop: by name when the device answers to <host>.local, which the certificate names" {
    LOGIN_DESKTOP_FP="${FP}"
    LOGIN_HOST="attic"
    LOGIN_ADDRESS="192.168.1.50"
    LOGIN_MDNS="yes"
    run kura_issue
    output_has "https://attic.local"
    ! output_has "https://192.168.1.50"
    LOGIN_MDNS=""
    run kura_issue
    output_has "https://192.168.1.50"
}

@test "desktop: the panel still fits 120 columns with the desktop lines" {
    LOGIN_DESKTOP_FP="${FP}"
    LOGIN_PASSWORD="abcd-efgh-jkmn"
    run kura_issue
    local plain
    plain=$(printf '%s\n' "$output" | sed $'s/\033\\[[0-9;]*m//g; s/\033\\][P][0-9A-F][0-9a-f]\\{6\\}//g')
    [ "$(printf '%s\n' "${plain}" | perl -CS -ne 'print "$.\n" if length($_) - 1 > 120')" = "" ]
    [ "$(printf '%s\n' "${plain}" | perl -CS -Mutf8 -ne 'print index($_, "│"), "\n" if /│/' | sort -u | wc -l | tr -d ' ')" = 1 ]
}

@test "kura-issue: reads the desktop's fingerprint once the certificate exists" {
    kura_issue_env
    echo "${FP}" > "${BATS_TEST_TMPDIR}/fingerprint"
    export KURA_DESKTOP_FINGERPRINT="${BATS_TEST_TMPDIR}/fingerprint"
    run "${REPO_ROOT}/scripts/common/kura-issue"
    [ "$status" -eq 0 ]
    file_has "${KURA_ISSUE}" "SHA-256 4F:9A:3B:10 .. 7E:C2:18:05"
    rm "${BATS_TEST_TMPDIR}/fingerprint"
    run "${REPO_ROOT}/scripts/common/kura-issue"
    ! file_has "${KURA_ISSUE}" "https://"
}

CA_FP="A1:B2:C3:D4:22:33:44:55:66:77:88:99:AA:BB:CC:DD:EE:FF:00:11:22:33:44:55:66:77:88:99:0A:0B:0C:0D"

@test "desktop: the fingerprint of Kura's own certificate, to compare before trusting it (ADR-046)" {
    LOGIN_DESKTOP_FP="${FP}"
    LOGIN_CA_FP="${CA_FP}"
    run kura_issue
    output_has "Trust"
    output_has "SHA-256 A1:B2:C3:D4 .. 0A:0B:0C:0D"
    output_has "SHA-256 4F:9A:3B:10 .. 7E:C2:18:05"
    # None without an authority, and none without a desktop to open
    LOGIN_CA_FP=""
    run kura_issue
    ! output_has "Trust"
    LOGIN_DESKTOP_FP=""
    LOGIN_CA_FP="${CA_FP}"
    run kura_issue
    ! output_has "A1:B2:C3:D4"
}

@test "kura-issue: reads the authority's fingerprint, and only one that is a fingerprint" {
    kura_issue_env
    echo "${FP}" > "${BATS_TEST_TMPDIR}/fingerprint"
    echo "${CA_FP}" > "${BATS_TEST_TMPDIR}/ca-fingerprint"
    export KURA_DESKTOP_FINGERPRINT="${BATS_TEST_TMPDIR}/fingerprint"
    export KURA_CA_FINGERPRINT="${BATS_TEST_TMPDIR}/ca-fingerprint"
    run "${REPO_ROOT}/scripts/common/kura-issue"
    [ "$status" -eq 0 ]
    file_has "${KURA_ISSUE}" "SHA-256 A1:B2:C3:D4 .. 0A:0B:0C:0D"
    # The desktop's server owns that folder: what it could write there is not shown as it is
    printf '\\4 \033[31m owned\n' > "${BATS_TEST_TMPDIR}/ca-fingerprint"
    run "${REPO_ROOT}/scripts/common/kura-issue"
    [ "$status" -eq 0 ]
    ! file_has "${KURA_ISSUE}" "owned"
    ! file_has "${KURA_ISSUE}" "Trust"
    cp "${BATS_TEST_TMPDIR}/ca-fingerprint" "${BATS_TEST_TMPDIR}/fingerprint"
    run "${REPO_ROOT}/scripts/common/kura-issue"
    ! file_has "${KURA_ISSUE}" "owned"
    ! file_has "${KURA_ISSUE}" "https://"
}

@test "a new Kura version and a pending restart show in the panel, with what to type" {
    LOGIN_UPGRADE="Kura 0.6.1"
    LOGIN_RESTART="yes"
    run kura_issue "The lightweight OS for your home server." 9146ff
    output_has "Kura 0.6.1 available"
    output_has "sudo apt update && sudo apt full-upgrade"
    output_has "restart required · sudo reboot"
    LOGIN_UPGRADE="" LOGIN_RESTART=""
    run kura_issue "The lightweight OS for your home server." 9146ff
    ! output_has "available" || false
    ! output_has "restart required" || false
}

# ---- the device's own facts: a closed box, sized to what it holds ----

device_facts() {
    LOGIN_HOST="AdminWorks" LOGIN_ADDRESS="10.0.5.98"
    LOGIN_SYSTEM="Debian GNU/Linux 13 (trixie) · x86_64"
}

# plain: the screen without colour and palette escapes
plain() { printf '%s\n' "$output" | sed $'s/\033\\[[0-9;]*[A-Za-z]//g; s/\033\\][P][0-9A-F][0-9a-f]\\{6\\}//g'; }

@test "with the device's facts the panel is a closed box: every line ends at its right edge" {
    device_facts
    LOGIN_SETUP="partly applied: disk layout failed (mounting /var/lib/docker; journalctl -u 'kura-storage*')"
    LOGIN_PASSWORD="55p4-rfhf-3fj5"
    run kura_issue
    [ "$status" -eq 0 ]
    output_has "AdminWorks"
    output_has "ssh chris@10.0.5.98"
    output_has "Kura 0.4.2 · Debian GNU/Linux 13 (trixie) · x86_64"
    ! output_has '\4' || false
    # one column for the left edge, one for the right, on every panel line
    [ "$(plain | perl -CS -Mutf8 -ne 'print index($_, "│"), " ", rindex($_, "│"), "\n" if /│/' | sort -u | wc -l | tr -d ' ')" = 1 ]
    [ "$(plain | perl -CS -Mutf8 -ne 'print rindex($_, "┐") - index($_, "┌"), "\n" if /┌/; print rindex($_, "┘") - index($_, "└"), "\n" if /└/' | sort -u | wc -l | tr -d ' ')" = 1 ]
    # ... and nothing passes the console's width: long lines are wrapped inside
    [ "$(plain | perl -CS -ne 'print "$.\n" if length($_) - 1 > 120')" = "" ]
    output_has "disk layout failed"
    output_has "'kura-storage*')"
}

@test "without an address yet, the box says so and offers no address to connect to" {
    device_facts
    LOGIN_ADDRESS=""
    run kura_issue
    output_has "none yet"
    ! output_has "ssh chris@" || false
}

@test "a wide console gets the whole screen centred, and the login prompt under it" {
    device_facts
    LOGIN_COLS=240
    run kura_issue
    # every drawn line starts well inside the screen, the same on both sides
    [ "$(plain | perl -CS -ne 'next unless /\S/; /^( *)/; print length($1), "\n"' | sort -n | head -1)" -ge 40 ]
    [ "$(plain | perl -CS -ne 'chomp; print "$.\n" if length($_) > 200')" = "" ]
    # the screen ends with the prompt's indent, no newline after it
    matches "$(plain | tail -1)" "  *"
    LOGIN_COLS=120
    run kura_issue
    [ "$(plain | perl -CS -ne 'next unless /\S/; /^( *)/; print length($1), "\n"' | sort -n | head -1)" -eq 6 ]
}

@test "the storehouse character, drawn in blocks beside the logo, where the console has the room" {
    device_facts
    LOGIN_COLS=240
    run kura_issue
    output_has "▀▀▀▀▀██▀▀▀▀▀▀██▀▀▀▀▀"
    # the character, then the logo beside it, then the panel, on the same lines
    matches "$output" "*     ██      ██     *┌──*"
    matches "$output" "*▄▄         ██ ▀█▄ *██   ██ ██    ██ ██████   █████*│*"
    LOGIN_COLS=120
    run kura_issue
    ! output_has "▀▀▀▀▀██" || false
    matches "$output" "*██   ██ ██    ██ ██████   █████*┌──*"
}

@test "kura-issue: gives the screen this device's name, address and system" {
    kura_issue_env
    hostname() { echo AdminWorks; }
    ip() { echo "2: eno1    inet 10.0.5.98/24 brd 10.0.5.255 scope global dynamic eno1"; }
    uname() { echo x86_64; }
    export -f hostname ip uname
    printf 'PRETTY_NAME="Debian GNU/Linux 13 (trixie)"\n' > "${BATS_TEST_TMPDIR}/os-release"
    export KURA_OS_RELEASE="${BATS_TEST_TMPDIR}/os-release"
    run "${REPO_ROOT}/scripts/common/kura-issue"
    [ "$status" -eq 0 ]
    file_has "${KURA_ISSUE}" "AdminWorks"
    file_has "${KURA_ISSUE}" "ssh chris@10.0.5.98"
    file_has "${KURA_ISSUE}" "Kura 0.4.2 · Debian GNU/Linux 13 (trixie) · x86_64"
    file_has "${KURA_ISSUE}" "┐"
}

@test "kura-issue: a name or system text with escapes or control characters cannot draw on the screen" {
    kura_issue_env
    hostname() { printf 'nuc\\4\033[2Jx\n'; }
    ip() { echo "2: eno1    inet 10.0.5.98/24 scope global eno1"; }
    uname() { echo x86_64; }
    export -f hostname ip uname
    printf 'PRETTY_NAME="Debian \\\\n\\\\S 13"\n' > "${BATS_TEST_TMPDIR}/os-release"
    export KURA_OS_RELEASE="${BATS_TEST_TMPDIR}/os-release"
    run "${REPO_ROOT}/scripts/common/kura-issue"
    [ "$status" -eq 0 ]
    # the name without its backslash and escape character, as plain text
    file_has "${KURA_ISSUE}" "nuc4[2Jx"
    file_has "${KURA_ISSUE}" "Debian nS 13"
    # the only backslashes left are the date and time agetty fills in
    [ "$(grep -o '\\.' "${KURA_ISSUE}" | sort -u | tr -d '\n')" = '\d\t' ]
}
