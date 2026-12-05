#!/usr/bin/env bats
# scripts/common/disk-image.sh: the loop device's partitions are there before
# anyone formats them. losetup returns before udev has made <loop>p1.

setup() {
    BIN="${BATS_TEST_TMPDIR}/bin"; mkdir -p "${BIN}"
    LOOPDEV="${BATS_TEST_TMPDIR}/loop0"
    export LOOPDEV CALLS="${BATS_TEST_TMPDIR}/calls" APPEAR_AFTER=0
    printf '#!/bin/sh\necho "%s"\n' "${LOOPDEV}" > "${BIN}/losetup"
    printf '#!/bin/sh\nexit 0\n' > "${BIN}/modprobe"
    printf '#!/bin/sh\nexit 0\n' > "${BIN}/udevadm"
    printf '#!/bin/sh\nexit 0\n' > "${BIN}/sleep"
    # partx -g: two partitions in the image; partx -u: the nodes appear after
    # APPEAR_AFTER calls (never, when it is "never")
    cat > "${BIN}/partx" <<'STUB'
#!/bin/sh
case "$1" in
    -g) printf '1\n2\n' ;;
    -u) echo x >> "${CALLS}"
        [ "${APPEAR_AFTER}" = never ] && exit 0
        [ "$(wc -l < "${CALLS}")" -ge "${APPEAR_AFTER}" ] && touch "${LOOPDEV}p1" "${LOOPDEV}p2" ;;
esac
exit 0
STUB
    chmod +x "${BIN}"/*
    PATH="${BIN}:${PATH}"
    source "${BATS_TEST_DIRNAME}/../../scripts/common/disk-image.sh"
}

@test "disk_image_attach: returns once every partition of the image has its device" {
    APPEAR_AFTER=3
    disk_image_attach "${BATS_TEST_TMPDIR}/img"
    [ "${DISK_IMAGE_LOOP}" = "${LOOPDEV}" ]
    [ -e "${LOOPDEV}p1" ]
    [ -e "${LOOPDEV}p2" ]
    [ "$(wc -l < "${CALLS}")" -eq 3 ]
}

@test "disk_image_attach: partitions that never appear stop the build, naming the device" {
    APPEAR_AFTER=never
    run disk_image_attach "${BATS_TEST_TMPDIR}/img"
    [ "$status" -ne 0 ]
    [[ "$output" == *"${LOOPDEV}p1 did not appear"* ]]
}
