#!/bin/bash
# Build the mainline sm8150 kernel for vayu as a Debian package -> out/kernel/
# Runs as root in a Debian container (arm64 native or amd64 cross build).
set -euo pipefail
. "$(dirname "$0")/common.sh"

export DEBIAN_FRONTEND=noninteractive
apt-get update -qq
apt-get install -y -qq --no-install-recommends \
    build-essential bc bison flex cpio kmod rsync python3 perl patch curl ca-certificates \
    libssl-dev libelf-dev libdw-dev dpkg-dev lsb-release debhelper xz-utils zstd \
    clang lld llvm >/dev/null
[ "$(uname -m)" = aarch64 ] || apt-get install -y -qq --no-install-recommends \
    gcc-aarch64-linux-gnu libc6-dev-arm64-cross >/dev/null

tarball="$DL/linux-$KERNEL_TAG.tar.gz"
fetch "$KERNEL_URL" "$tarball" "$KERNEL_SHA512"
rm -rf "${WORK:?}/kernel"
mkdir -p "$WORK/kernel/linux" "$DEBS"
tar -xzf "$tarball" -C "$WORK/kernel/linux" --strip-components=1
cd "$WORK/kernel/linux"

for p in "$TOP"/kernel/patches/*.patch; do
    log "Applying $(basename "$p")"
    patch -p1 --forward --no-backup-if-mismatch < "$p" || die "$(basename "$p") does not apply"
done

MAKE=(make ARCH=arm64 LLVM=1 CROSS_COMPILE=aarch64-linux-gnu- -j"$(nproc)")
cp "$TOP/kernel/config-sm8150.aarch64" .config
ARCH=arm64 LLVM=1 ./scripts/kconfig/merge_config.sh -m .config "$TOP/kernel/tuxphone-vayu.config"
"${MAKE[@]}" olddefconfig
"$TOP/scripts/check-config.sh" .config "$TOP/kernel/tuxphone-vayu.config"
if [ "${CONFIG_ONLY:-0}" = 1 ]; then exit 0; fi

krel="$("${MAKE[@]}" -s kernelrelease)"
log "Building linux-image-$krel"
export KDEB_CHANGELOG_DIST=unstable DPKG_FLAGS=-d
export DEB_BUILD_PROFILES="pkg.linux-upstream.nokernelheaders pkg.linux-upstream.nokerneldbg"
# Uncompressed Image: ukify and mkosi want a kernel they can read.
"${MAKE[@]}" KBUILD_IMAGE=arch/arm64/boot/Image KBUILD_DEBARCH=arm64 \
    KDEB_PKGVERSION="$krel-${BUILD_NUMBER:-1}" \
    KBUILD_BUILD_USER=tuxphone KBUILD_BUILD_HOST=vayu bindeb-pkg

rm -f "${DEBS:?}"/linux-image-*.deb
cp "$WORK/kernel/linux-image-${krel}"_*_arm64.deb "$DEBS/"
dpkg-deb -c "$DEBS"/linux-image-*.deb > "$WORK/kernel/files.txt"
for panel in huaxing tianma; do
    grep -q "sm8150-xiaomi-vayu-$panel.dtb" "$WORK/kernel/files.txt" \
        || die "Device tree for $panel missing in the kernel package"
done
ls -lh "$DEBS"
