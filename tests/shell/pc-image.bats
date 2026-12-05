#!/usr/bin/env bats
# tests/shell/pc-image.bats — the x86 PC disk image (target pc): GPT with an
# EFI partition (Debian's signed shim + GRUB, so Secure Boot works) and an
# ext4 root, built for real hardware such as the Intel NUC.

REPO_ROOT="${BATS_TEST_DIRNAME}/../.."

setup() {
    load test_helper
    # shellcheck disable=SC1091
    source "${REPO_ROOT}/scripts/x86_64/pc-image.sh"
}

@test "pc_partition_table: GPT, EFI system partition first, Linux root second" {
    run pc_partition_table 256
    [ "$status" -eq 0 ]
    file_has <(echo "$output") "label: gpt"
    file_has <(echo "$output") "start=${PC_EFI_START}, size=524288, type=C12A7328-F81F-11D2-BA4B-00A0C93EC93B"
    file_has <(echo "$output") "start=$(( PC_EFI_START + 524288 )), type=0FC63DAF-8483-4772-8E79-3D69D8477DE4"
}

@test "pc_grub_cfg: boots Debian's kernel symlinks, so kernel updates take effect" {
    run pc_grub_cfg 1111-uuid 2222-partuuid Kura
    [ "$status" -eq 0 ]
    file_has <(echo "$output") "search --no-floppy --fs-uuid --set=root 1111-uuid"
    file_has <(echo "$output") "linux /vmlinuz root=PARTUUID=2222-partuuid ro"
    file_has <(echo "$output") "initrd /initrd.img"
    file_has <(echo "$output") 'menuentry "Kura"'
    # the kernel before the last upgrade, if the new one fails
    file_has <(echo "$output") "linux /vmlinuz.old root=PARTUUID=2222-partuuid ro"
    file_has <(echo "$output") "initrd /initrd.img.old"
}

@test "pc_grub_cfg: the screen is the main console (rescue prompts appear there)" {
    run pc_grub_cfg 1111-uuid 2222-partuuid Kura
    file_has <(echo "$output") "console=ttyS0,115200 console=tty0"
}

@test "pc_grub_cfg: the menu in Kura's colours, the screen's best mode kept for Linux" {
    run pc_grub_cfg 1111-uuid 2222-partuuid Kura
    # by name: the font built into the signed GRUB (none loads from disk
    # under Secure Boot)
    output_has 'loadfont unicode'
    # a 720p menu, so the built-in 16 px font reads larger (no other font
    # loads under Secure Boot) ...
    output_has "set gfxmode=1280x720,1024x768,auto"
    # the firmware's display only: GRUB's native VM drivers leave Linux
    # with the wrong screen format
    # all_video holds the drivers: unloaded first, or GRUB refuses the rest
    [ "$(grep -n 'rmmod all_video' <<< "$output" | cut -d: -f1)" -lt "$(grep -n 'rmmod video_bochs' <<< "$output" | cut -d: -f1)" ]
    output_has "rmmod video_bochs"
    output_has "rmmod video_cirrus"
    output_has "insmod efi_gop"
    [ -z "$(grep 'insmod all_video' <<< "$output")" ]
    output_has "terminal_output gfxterm"
    output_has 'set theme=${prefix}/themes/kura/theme.txt'
    output_has "set gfxpayload=keep"
    # without graphics, the text menu: light purple instead of the white bar
    output_has "set menu_color_highlight=black/light-magenta"
    # the look comes before the entries
    [ "$(grep -n 'theme=' <<< "$output" | cut -d: -f1)" -lt "$(grep -n 'menuentry' <<< "$output" | head -1 | cut -d: -f1)" ]
}

@test "pc_grub_cfg: each entry goes back to the screen's best mode before Linux starts" {
    run pc_grub_cfg 1111-uuid 2222-partuuid Kura
    output_has "function best_mode {"
    output_has "    set gfxmode=auto"
    [ "$(grep -c '^    best_mode$' <<< "$output")" -eq 2 ]
    # before the kernel is loaded
    [ "$(grep -n '^    best_mode$' <<< "$output" | head -1 | cut -d: -f1)" -lt "$(grep -n 'linux /vmlinuz ' <<< "$output" | cut -d: -f1)" ]
}

@test "the GRUB theme: navy, light text, the selected entry on Kura's light purple" {
    local dir="${REPO_ROOT}/overlay/x86_64/usr/share/grub/themes/kura" piece
    file_has "${dir}/theme.txt" 'desktop-color: "#0f172a"'
    file_has "${dir}/theme.txt" 'item_color = "#e2e8f0"'
    file_has "${dir}/theme.txt" 'selected_item_color = "#0f172a"'
    file_has "${dir}/theme.txt" 'selected_item_pixmap_style = "select_*.png"'
    file_has "${dir}/theme.txt" 'id = "__timeout__"'
    # every box pattern names its pieces with a *: GRUB stops on an error
    # (and a "Press any key") for one without, such as terminal-box: ""
    [ -z "$(grep -E '(terminal-box|_pixmap_style)' "${dir}/theme.txt" | grep -v '\*')" ]
    for piece in nw n ne w c e sw s se; do
        [ "$(head -c 8 "${dir}/select_${piece}.png" | od -An -tx1 | tr -d ' ')" = "89504e470d0a1a0a" ]
    done
    # the 1x1 pixel is #a970ff
    python3 - "${dir}/select_c.png" <<'EOF'
import sys, zlib
data = open(sys.argv[1], 'rb').read()
idat = data[data.index(b'IDAT') + 4:]
assert zlib.decompress(idat[:idat.index(b'IEND') - 8])[1:4] == bytes.fromhex('a970ff')
EOF
}

@test "the GRUB theme and font go on the EFI partition, and are kept current" {
    local list="${REPO_ROOT}/scripts/x86_64/efi-files.list"
    file_has "${list}" "usr/share/grub/themes/kura/theme.txt EFI/debian/themes/kura/theme.txt"
    file_has "${list}" "usr/share/grub/themes/kura/select_c.png EFI/debian/themes/kura/select_c.png"
}

@test "pc_fstab: root checked at boot and remounted read-only on errors; EFI partition private" {
    run pc_fstab 2222-partuuid 3333-partuuid
    [ "$status" -eq 0 ]
    file_has <(echo "$output") "PARTUUID=2222-partuuid / ext4 errors=remount-ro 0 1"
    file_has <(echo "$output") "PARTUUID=3333-partuuid /boot/efi vfat umask=0077,nofail 0 2"
}

@test "pc_efi_files: Debian's signed GRUB, then shim at the removable boot path" {
    run pc_efi_files
    [ "$status" -eq 0 ]
    [ "${lines[0]}" = "usr/lib/grub/x86_64-efi-signed/grubx64.efi.signed EFI/BOOT/grubx64.efi" ]
    [ "${lines[1]}" = "usr/lib/shim/shimx64.efi.signed EFI/BOOT/BOOTX64.EFI" ]
    [ "${PC_GRUB_CFG}" = "EFI/debian/grub.cfg" ]
}

# ---- sync-efi: shim and GRUB updates reach the EFI partition ----

sync_root() {
    SYNC_ROOT="${BATS_TEST_TMPDIR}/sys"
    mkdir -p "${SYNC_ROOT}/usr/lib/shim" "${SYNC_ROOT}/usr/lib/grub/x86_64-efi-signed" \
             "${SYNC_ROOT}/boot/efi/EFI/BOOT"
    echo shim-2 > "${SYNC_ROOT}/usr/lib/shim/shimx64.efi.signed"
    echo grub-2 > "${SYNC_ROOT}/usr/lib/grub/x86_64-efi-signed/grubx64.efi.signed"
    echo shim-1 > "${SYNC_ROOT}/boot/efi/EFI/BOOT/BOOTX64.EFI"
    echo grub-2 > "${SYNC_ROOT}/boot/efi/EFI/BOOT/grubx64.efi"
    export SYNC_ROOT
}

@test "sync-efi: copies a newer shim or GRUB onto the mounted EFI partition" {
    sync_root
    mountpoint() { return 0; }
    export -f mountpoint
    run "${REPO_ROOT}/scripts/x86_64/sync-efi.sh"
    [ "$status" -eq 0 ]
    [ "$(cat "${SYNC_ROOT}/boot/efi/EFI/BOOT/BOOTX64.EFI")" = "shim-2" ]
    [ "$(cat "${SYNC_ROOT}/boot/efi/EFI/BOOT/grubx64.efi")" = "grub-2" ]
    output_has "EFI/BOOT/BOOTX64.EFI"
    run grep -q "grubx64" <<< "$output"   # unchanged, so not copied
    [ "$status" -ne 0 ]
}

@test "sync-efi: does nothing when the EFI partition is not mounted" {
    sync_root
    mountpoint() { return 1; }
    export -f mountpoint
    run "${REPO_ROOT}/scripts/x86_64/sync-efi.sh"
    [ "$status" -eq 0 ]
    [ "$(cat "${SYNC_ROOT}/boot/efi/EFI/BOOT/BOOTX64.EFI")" = "shim-1" ]
}

# ---- rootfs for real hardware ----

@test "packages-x86_64.list: signed boot chain, firmware and microcode" {
    local list="${REPO_ROOT}/config/packages-x86_64.list"
    for pkg in linux-image-amd64 shim-signed grub-efi-amd64-signed firmware-iwlwifi \
               firmware-realtek firmware-misc-nonfree intel-microcode amd64-microcode; do
        grep -qx "${pkg}" "${list}"
    done
}

@test "x86 configure-repos: adds non-free-firmware and the update suites (DEB822 and sources.list)" {
    local rootfs="${BATS_TEST_TMPDIR}/rootfs"
    mkdir -p "${rootfs}/etc/apt/sources.list.d"
    printf 'ID=debian\nVERSION_CODENAME=trixie\n' > "${rootfs}/etc/os-release"
    printf 'Types: deb\nSuites: trixie\nComponents: main\n' > "${rootfs}/etc/apt/sources.list.d/debian.sources"
    run "${REPO_ROOT}/scripts/x86_64/configure-repos.sh" "${rootfs}"
    [ "$status" -eq 0 ]
    file_has "${rootfs}/etc/apt/sources.list.d/debian.sources" "Components: main non-free-firmware"
    rm "${rootfs}/etc/apt/sources.list.d/debian.sources"
    echo "deb http://deb.debian.org/debian trixie main" > "${rootfs}/etc/apt/sources.list"
    run "${REPO_ROOT}/scripts/x86_64/configure-repos.sh" "${rootfs}"
    file_has "${rootfs}/etc/apt/sources.list" "trixie main non-free-firmware"
    file_has "${rootfs}/etc/apt/sources.list" "trixie-security main non-free-firmware"
}

# ---- sync-efi: GRUB's menu follows the release (ADR-041) ----

UUID="11111111-2222-3333-4444-555555555555"
PARTUUID="aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee"

# menu_root [old]: a mounted EFI partition whose menu is this release's, or
# an older release's (no best_mode, other kernel arguments) with "old"
menu_root() {
    sync_root
    mountpoint() { return 0; }
    export -f mountpoint
    MENU="${SYNC_ROOT}/boot/efi/${PC_GRUB_CFG}"
    WRITTEN="${SYNC_ROOT}/var/lib/kura/grub.cfg.written"
    export SYNC_STATE="${WRITTEN}"
    mkdir -p "$(dirname "${MENU}")"
    pc_grub_cfg "${UUID}" "${PARTUUID}" "Kura" > "${BATS_TEST_TMPDIR}/current.cfg"
    if [ "${1:-}" = old ]; then
        grep -v -e best_mode -e gfxpayload "${BATS_TEST_TMPDIR}/current.cfg" | sed 's/ quiet splash/ quiet/' > "${MENU}"
    else
        cp "${BATS_TEST_TMPDIR}/current.cfg" "${MENU}"
    fi
}

@test "sync-efi: an older menu that Kura wrote becomes this release's, for the same root, and the old one is kept" {
    menu_root old
    mkdir -p "$(dirname "${WRITTEN}")"
    cp "${MENU}" "${WRITTEN}"
    cp "${MENU}" "${BATS_TEST_TMPDIR}/old.cfg"
    run "${REPO_ROOT}/scripts/x86_64/sync-efi.sh"
    [ "$status" -eq 0 ]
    cmp "${MENU}" "${BATS_TEST_TMPDIR}/current.cfg"
    cmp "${MENU}.previous" "${BATS_TEST_TMPDIR}/old.cfg"
    cmp "${WRITTEN}" "${MENU}"
    [ ! -e "${MENU}.new" ]
    output_has "${PC_GRUB_CFG}"
}

@test "sync-efi: a different menu with no record of who wrote it is left alone, and not recorded" {
    menu_root old
    cp "${MENU}" "${BATS_TEST_TMPDIR}/old.cfg"
    run "${REPO_ROOT}/scripts/x86_64/sync-efi.sh"
    [ "$status" -eq 0 ]
    cmp "${MENU}" "${BATS_TEST_TMPDIR}/old.cfg"
    [ ! -e "${WRITTEN}" ]
    [ ! -e "${MENU}.previous" ]
    output_has "left as it is"
}

@test "sync-efi: a menu that cannot be written whole never replaces the one that boots" {
    menu_root old
    mkdir -p "$(dirname "${WRITTEN}")"
    cp "${MENU}" "${WRITTEN}"
    cp "${MENU}" "${BATS_TEST_TMPDIR}/old.cfg"
    mkdir "${MENU}.new"     # the write of the new menu fails
    run "${REPO_ROOT}/scripts/x86_64/sync-efi.sh"
    [ "$status" -eq 0 ]
    cmp "${MENU}" "${BATS_TEST_TMPDIR}/old.cfg"
    cmp "${WRITTEN}" "${BATS_TEST_TMPDIR}/old.cfg"
    output_has "WARNING"
}

@test "sync-efi: this release's menu is left as it is, and remembered" {
    menu_root
    run "${REPO_ROOT}/scripts/x86_64/sync-efi.sh"
    [ "$status" -eq 0 ]
    cmp "${MENU}" "${BATS_TEST_TMPDIR}/current.cfg"
    [ ! -e "${MENU}.previous" ]
    cmp "${WRITTEN}" "${MENU}"
}

@test "sync-efi: a menu the owner changed since Kura wrote it is left alone" {
    menu_root old
    mkdir -p "$(dirname "${WRITTEN}")"
    cp "${MENU}" "${WRITTEN}"
    sed -i.bak 's/ ro / ro nomodeset /' "${MENU}" && rm -f "${MENU}.bak"
    cp "${MENU}" "${BATS_TEST_TMPDIR}/edited.cfg"
    run "${REPO_ROOT}/scripts/x86_64/sync-efi.sh"
    [ "$status" -eq 0 ]
    cmp "${MENU}" "${BATS_TEST_TMPDIR}/edited.cfg"
    output_has "left as it is"
}

@test "sync-efi: a menu it cannot read the root from is left alone" {
    menu_root old
    echo "configfile /elsewhere.cfg" > "${MENU}"
    run "${REPO_ROOT}/scripts/x86_64/sync-efi.sh"
    [ "$status" -eq 0 ]
    [ "$(cat "${MENU}")" = "configfile /elsewhere.cfg" ]
    [ ! -e "${MENU}.previous" ]
}

@test "sync-efi: a name with a quote or a root that is not an id never reaches the menu" {
    menu_root old
    sed -i.bak "s/${PARTUUID}/x;reboot/" "${MENU}" && rm -f "${MENU}.bak"
    cp "${MENU}" "${BATS_TEST_TMPDIR}/odd.cfg"
    run "${REPO_ROOT}/scripts/x86_64/sync-efi.sh"
    [ "$status" -eq 0 ]
    cmp "${MENU}" "${BATS_TEST_TMPDIR}/odd.cfg"
}

@test "x86 customize-rootfs: installs the EFI sync run after every APT change" {
    local rootfs="${BATS_TEST_TMPDIR}/rootfs"
    mkdir -p "${rootfs}"
    run "${REPO_ROOT}/scripts/x86_64/customize-rootfs.sh" "${rootfs}"
    [ "$status" -eq 0 ]
    [ -x "${rootfs}/usr/lib/kura/sync-efi.sh" ]
    [ -f "${rootfs}/usr/lib/kura/efi-files.list" ]
    [ -f "${rootfs}/usr/lib/kura/pc-image.sh" ]
    file_has "${rootfs}/etc/apt/apt.conf.d/90kura-efi" "DPkg::Post-Invoke"
    file_has "${rootfs}/etc/apt/apt.conf.d/90kura-efi" "/usr/lib/kura/sync-efi.sh"
}

@test "x86 customize-rootfs: the QEMU guest agent is left to start only in VMs" {
    local rootfs="${BATS_TEST_TMPDIR}/rootfs"
    mkdir -p "${rootfs}"
    run "${REPO_ROOT}/scripts/x86_64/customize-rootfs.sh" "${rootfs}"
    [ ! -L "${rootfs}/etc/systemd/system/multi-user.target.wants/qemu-guest-agent.service" ]
}

# A PC without a serial port still has the device's name, and its kernel
# still calls it a console, so systemd starts a login prompt on it that
# fails and restarts for ever. The prompt starts only if the port answers.
@test "x86 customize-rootfs: a serial login prompt starts only on a port that answers" {
    local rootfs="${BATS_TEST_TMPDIR}/rootfs" dropin
    mkdir -p "${rootfs}"
    run "${REPO_ROOT}/scripts/x86_64/customize-rootfs.sh" "${rootfs}"
    [ "$status" -eq 0 ]
    dropin="${rootfs}/usr/lib/systemd/system/serial-getty@.service.d/10-kura.conf"
    grep -qxF "[Service]" "${dropin}"
    grep -qxF "ExecCondition=/bin/sh -c 'stty -F /dev/%I >/dev/null 2>&1'" "${dropin}"
    # no prompt is forced: systemd starts one where the kernel has a serial console
    [ -z "$(find "${rootfs}/etc" -name 'serial-getty*' 2>/dev/null)" ]
    grep -qF 'console=ttyS0,115200 console=tty0' "${REPO_ROOT}/scripts/x86_64/pc-image.sh"
    # the kura package owns the check, so a device that upgrades gets it
    source "${REPO_ROOT}/scripts/packaging/kura-package.sh"
    run kura_owned "${rootfs}" kura
    output_has "usr/lib/systemd/system/serial-getty@.service.d/10-kura.conf"
}

@test "x86 customize-rootfs: keeps firmware, drivers and time zones" {
    local rootfs="${BATS_TEST_TMPDIR}/rootfs"
    mkdir -p "${rootfs}/usr/lib/firmware/intel" "${rootfs}/usr/share/zoneinfo/Europe" \
             "${rootfs}/lib/modules/6.12.0-amd64/kernel/drivers/gpu"
    touch "${rootfs}/usr/lib/firmware/intel/ibt.sfi" "${rootfs}/usr/share/zoneinfo/Europe/Paris"
    run "${REPO_ROOT}/scripts/x86_64/customize-rootfs.sh" "${rootfs}"
    [ "$status" -eq 0 ]
    [ -f "${rootfs}/usr/lib/firmware/intel/ibt.sfi" ]
    [ -f "${rootfs}/usr/share/zoneinfo/Europe/Paris" ]
    [ -d "${rootfs}/lib/modules/6.12.0-amd64/kernel/drivers/gpu" ]
}
