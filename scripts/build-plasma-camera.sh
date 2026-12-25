#!/bin/bash
# Build KDE's camera app with the video fixes -> out/plasma-camera/
# Runs as root in a debian:sid arm64 container: same libraries as the image.
set -euo pipefail
. "$(dirname "$0")/common.sh"
[ "$(uname -m)" = aarch64 ] || die "plasma-camera is only built on arm64"

if [ -z "${SKIP_DEPS:-}" ]; then
    export DEBIAN_FRONTEND=noninteractive
    sed -i 's/^Types: deb$/Types: deb deb-src/' /etc/apt/sources.list.d/debian.sources
    apt-get update -qq
    apt-get install -y -qq --no-install-recommends ca-certificates curl patch ninja-build xz-utils >/dev/null
    apt-get build-dep -y -qq --no-install-recommends plasma-camera >/dev/null
fi

tarball="$DL/plasma-camera-$PLASMA_CAMERA_VERSION.tar.xz"
fetch "$PLASMA_CAMERA_URL" "$tarball" "$PLASMA_CAMERA_SHA512"
rm -rf "${WORK:?}/plasma-camera"
mkdir -p "$WORK/plasma-camera" "$TOP/out/plasma-camera"
tar -xJf "$tarball" -C "$WORK/plasma-camera" --strip-components=1
cd "$WORK/plasma-camera"
for p in "$TOP"/plasma-camera/*.patch; do
    log "Applying $(basename "$p")"
    patch -p1 --forward --no-backup-if-mismatch < "$p" || die "$(basename "$p") does not apply"
done

cmake -G Ninja -B build -DCMAKE_BUILD_TYPE=RelWithDebInfo -DCMAKE_INSTALL_PREFIX=/usr -DBUILD_TESTING=OFF
ninja -C build
strip -o "$TOP/out/plasma-camera/plasma-camera" build/bin/plasma-camera
echo "$PLASMA_CAMERA_VERSION" > "$TOP/out/plasma-camera/version"
ls -l "$TOP/out/plasma-camera"
