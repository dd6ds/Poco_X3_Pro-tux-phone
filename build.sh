#!/bin/bash
# Build Tuxphone for the Xiaomi POCO X3 Pro (vayu).
#
#   ./build.sh kernel   kernel package             -> out/kernel/   (amd64 or arm64)
#   ./build.sh image    boot + userdata images     -> out/images/   (arm64 only)
#   ./build.sh          both
#
# Needs Docker, git, curl and about 40 GB of free disk space. mkosi runs in a
# privileged container, exactly like Tuxphone's own CI.
set -euo pipefail
cd "$(dirname "$0")"
. scripts/common.sh

step=${1:-all}
case "$step" in all|kernel|image) ;; *) sed -n '2,10p' "$0"; exit 2 ;; esac
command -v docker >/dev/null || die "docker is required"

if [ "$step" != kernel ] && [ "$(uname -m)" != aarch64 ]; then
    die "The image can only be built on arm64 (GitHub Actions does that, see README). Here you can run: ./build.sh kernel"
fi

build_kernel() {
    log "Kernel"
    docker run --rm -v "$TOP:/src" -w /src -e BUILD_NUMBER="${BUILD_NUMBER:-1}" \
        debian:trixie bash scripts/build-kernel.sh
}

build_image() {
    ls "$DEBS"/linux-image-*.deb >/dev/null 2>&1 || die "No kernel package, run ./build.sh kernel first"
    local tux="$WORK/tuxphone" dev fw
    [ ! -e "$tux" ] || die "$tux exists from an earlier build. Remove it first: sudo rm -r $tux"

    log "Tuxphone $TUXPHONE_COMMIT"
    git clone -q "$TUXPHONE_URL" "$tux"
    git -C "$tux" checkout -q --detach "$TUXPHONE_COMMIT"
    git -C "$tux" apply "$TOP/tuxphone/0001-add-sm8150-vayu.patch"
    mkdir -p "$tux/devices"
    cp -a "$TOP/tuxphone/devices/sm8150" "$tux/devices/"
    dev="$tux/devices/sm8150"
    mkdir -p "$dev/debs" "$dev/firmware"
    cp "$DEBS"/linux-image-*.deb "$dev/debs/"

    fw="$DL/firmware-xiaomi-vayu.tar.gz"
    fetch "$FIRMWARE_URL" "$fw" "$FIRMWARE_SHA512"
    tar -xzf "$fw" -C "$dev/firmware" --strip-components=3 --wildcards '*/lib/firmware/*'

    log "ModemManager"
    docker run --rm -v "$TOP:/src" -w /src debian:sid bash scripts/build-modemmanager.sh
    mkdir -p "$dev/modemmanager"
    cp "$TOP"/out/modemmanager/{ModemManager,version} "$dev/modemmanager/"

    log "Camera app"
    docker run --rm -v "$TOP:/src" -w /src debian:sid bash scripts/build-plasma-camera.sh
    mkdir -p "$dev/plasma-camera"
    cp "$TOP"/out/plasma-camera/{plasma-camera,version} "$dev/plasma-camera/"

    log "Image (this takes a while)"
    (
        cd "$tux"
        bash ci/load-builder.sh
        docker run --pull=never --rm -v "$tux:/src" -w /src tuxphone-builder:forky bash ci/sysupdated
        docker run --pull=never --rm --privileged -v "$tux:/src" -w /src tuxphone-builder:forky bash -euc '
            export DEBIAN_FRONTEND=noninteractive
            apt-get update
            apt-get install -y git curl ca-certificates python3-cairosvg imagemagick gnupg gpgv openssl \
                mkosi make gettext xz-utils android-sdk-libsparse-utils device-tree-compiler zstd
            git clone --depth 1 --branch v27.1 https://github.com/systemd/mkosi /opt/mkosi
            rm -f /opt/mkosi/mkosi/resources/mkosi-tools/mkosi.profiles/package-manager/mkosi.conf.d/debian-kali-ubuntu/mkosi.conf.d/dnf5.conf
            export PATH=/opt/mkosi/bin:$PATH XDG_CACHE_HOME=/src/work-cache
            ./build.sh sm8150
            chmod -R a+rX out'
    )
    mkdir -p "$TOP/out/images"
    cp "$tux"/out/sm8150/* "$TOP/out/images/"
    cp "$TOP/flash.sh" "$TOP/out/images/"
    (cd "$TOP/out/images" && sha256sum -c SHA256SUMS)
    ls -lh "$TOP/out/images"
}

[ "$step" = image ] || build_kernel
[ "$step" = kernel ] || build_image
log "Done"
