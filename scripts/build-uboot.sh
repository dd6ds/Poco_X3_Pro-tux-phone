#!/bin/bash
# Build U-Boot (tauchgang, the same tree Tuxphone's official devices use) as
# Android boot images, one per display panel -> out/uboot/
# Runs as root in a Debian container (arm64 native or amd64 cross build).
# Needs the kernel package: U-Boot runs with the device tree of the kernel.
set -euo pipefail
. "$(dirname "$0")/common.sh"

export DEBIAN_FRONTEND=noninteractive
apt-get update -qq
apt-get install -y -qq --no-install-recommends \
    build-essential bc bison flex python3 patch curl ca-certificates xxd \
    libssl-dev libgnutls28-dev uuid-dev >/dev/null
cross=
if [ "$(uname -m)" != aarch64 ]; then
    apt-get install -y -qq --no-install-recommends gcc-aarch64-linux-gnu >/dev/null
    cross=aarch64-linux-gnu-
fi

deb=$(ls "$DEBS"/linux-image-*.deb) || die "No kernel package, run ./build.sh kernel first"
tarball="$DL/u-boot-$UBOOT_COMMIT.tar.gz"
fetch "$UBOOT_URL" "$tarball" "$UBOOT_SHA512"
rm -rf "${WORK:?}/uboot"
mkdir -p "$WORK/uboot/src" "$WORK/uboot/deb" "$TOP/out/uboot"
dpkg-deb -x "$deb" "$WORK/uboot/deb"
tar -xzf "$tarball" -C "$WORK/uboot/src" --strip-components=1
cd "$WORK/uboot/src"
SOURCE_DATE_EPOCH=$(stat -c %Y Makefile)   # date of the commit
export SOURCE_DATE_EPOCH

for p in "$TOP"/uboot/*.patch; do
    log "Applying $(basename "$p")"
    patch -p1 --forward --no-backup-if-mismatch < "$p" || die "$(basename "$p") does not apply"
done

log "Building U-Boot $UBOOT_COMMIT"
MAKE=(make -s -j"$(nproc)" CROSS_COMPILE="$cross")
"${MAKE[@]}" qcom_defconfig qcom-phone.config tauchgang.config
# The built-in device tree is not used, but it has to exist.
scripts/config --set-str CONFIG_DEFAULT_DEVICE_TREE qcom/sm8150-mtp \
    --disable TOOLS_MKEFICAPSULE
"${MAKE[@]}" olddefconfig
# systemd-boot counts boot attempts by renaming files on the ESP.
for opt in FAT_RENAME BLKMAP EFI_BOOTMGR EFI_DT_FIXUP CMD_PAUSE; do
    grep -qx "CONFIG_$opt=y" .config || die "U-Boot without CONFIG_$opt"
done
"${MAKE[@]}" u-boot-nodtb.bin

rm -f "$TOP"/out/uboot/*
for panel in huaxing tianma; do
    dtb=$(find "$WORK/uboot/deb" -name "sm8150-xiaomi-vayu-$panel.dtb")
    [ -f "$dtb" ] || die "Device tree for $panel missing in the kernel package"
    python3 "$TOP/uboot/make-image.py" u-boot-nodtb.bin "$dtb" "$TOP/out/uboot/u-boot-vayu-$panel.img"
done
