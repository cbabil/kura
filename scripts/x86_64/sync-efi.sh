#!/bin/bash
# scripts/x86_64/sync-efi.sh
# Runs on the PC after every APT run (/etc/apt/apt.conf.d/90<brand>-efi):
# copies a newer signed GRUB or shim from their packages onto the EFI
# partition, which nothing else updates (the image has no grub-install), so
# security fixes and revocation-proof versions reach the boot path. GRUB's
# menu file follows the release the same way (ADR-041). Installed with
# efi-files.list and pc-image.sh next to it by
# scripts/x86_64/customize-rootfs.sh.

set -euo pipefail

ROOT="${SYNC_ROOT:-}"   # tests point this at a scratch root
EFI="${ROOT}/boot/efi"
LIST="${SYNC_EFI_LIST:-$(dirname "$0")/efi-files.list}"

mountpoint -q "${EFI}" || exit 0

while read -r src dest; do
    [ -f "${ROOT}/${src}" ] || continue
    cmp -s "${ROOT}/${src}" "${EFI}/${dest}" && continue
    mkdir -p "$(dirname "${EFI}/${dest}")"
    cp "${ROOT}/${src}" "${EFI}/${dest}.new"
    mv "${EFI}/${dest}.new" "${EFI}/${dest}"
    echo "Updated ${dest} on the EFI partition"
done < <(grep -v '^#' "${LIST}")

# ---- GRUB's menu ----
# The image build wrote it once; a release that changes it (the look, the
# kernel's arguments) reaches an installed device here. The root it boots is
# read from the menu on the device, never guessed, and a menu the owner
# changed since Kura last wrote it is left alone.

# shellcheck source=scripts/x86_64/pc-image.sh
source "${SYNC_PC_IMAGE:-$(dirname "$0")/pc-image.sh}"
MENU="${EFI}/${PC_GRUB_CFG}"
# the menu as Kura last wrote it
WRITTEN="${SYNC_STATE:-${ROOT}/var/lib/$(basename "$(dirname "$0")")/grub.cfg.written}"
ID='[0-9a-fA-F-]\{1,\}'

remember_menu() { mkdir -p "$(dirname "${WRITTEN}")" && cp "${MENU}" "${WRITTEN}"; }

sync_menu() {
    local fs part name new
    [ -f "${MENU}" ] || return 0
    fs=$(sed -n "s/^search --no-floppy --fs-uuid --set=root \(${ID}\)\$/\1/p" "${MENU}" | head -n 1)
    part=$(sed -n "s|^ *linux /vmlinuz root=PARTUUID=\(${ID}\) .*|\1|p" "${MENU}" | head -n 1)
    name=$(sed -n 's/^menuentry "\([A-Za-z0-9 ._-]\{1,\}\)" {$/\1/p' "${MENU}" | head -n 1)
    [ -n "${fs}" ] && [ -n "${part}" ] && [ -n "${name}" ] || return 0
    new=$(pc_grub_cfg "${fs}" "${part}" "${name}")
    if [ "${new}" = "$(cat "${MENU}")" ]; then
        cmp -s "${MENU}" "${WRITTEN}" || remember_menu
        return 0
    fi
    if [ -f "${WRITTEN}" ] && ! cmp -s "${MENU}" "${WRITTEN}"; then
        echo "${PC_GRUB_CFG} left as the owner changed it"
        return 0
    fi
    cp "${MENU}" "${MENU}.previous"
    printf '%s\n' "${new}" > "${MENU}.new"
    mv "${MENU}.new" "${MENU}"
    remember_menu
    echo "Updated ${PC_GRUB_CFG} on the EFI partition (the one before is ${PC_GRUB_CFG}.previous)"
}

sync_menu || echo "WARNING: GRUB's menu was not checked" >&2
sync
