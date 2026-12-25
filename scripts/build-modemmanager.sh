#!/bin/bash
# Build the ModemManager daemon with the SIM slot fix -> out/modemmanager/
# Runs as root in a debian:sid arm64 container: same libraries as the image.
set -euo pipefail
. "$(dirname "$0")/common.sh"
[ "$(uname -m)" = aarch64 ] || die "ModemManager is only built on arm64"

export DEBIAN_FRONTEND=noninteractive
apt-get update -qq
apt-get install -y -qq --no-install-recommends \
    gcc libc6-dev meson ninja-build pkgconf gettext patch curl ca-certificates xsltproc \
    bash-completion polkitd systemd-dev libdbus-1-dev libglib2.0-dev libgudev-1.0-dev \
    libmbim-glib-dev libqmi-glib-dev libqrtr-glib-dev libpolkit-gobject-1-dev libsystemd-dev >/dev/null

tarball="$DL/modemmanager-$MODEMMANAGER_VERSION.tar.gz"
fetch "$MODEMMANAGER_URL" "$tarball" "$MODEMMANAGER_SHA512"
rm -rf "${WORK:?}/modemmanager"
mkdir -p "$WORK/modemmanager" "$TOP/out/modemmanager"
tar -xzf "$tarball" -C "$WORK/modemmanager" --strip-components=1
cd "$WORK/modemmanager"
for p in "$TOP"/modemmanager/*.patch; do
    log "Applying $(basename "$p")"
    patch -p1 --forward --no-backup-if-mismatch < "$p" || die "$(basename "$p") does not apply"
done

export CFLAGS="-g -O2 -fstack-protector-strong -Wformat -Werror=format-security -D_FORTIFY_SOURCE=2 -mbranch-protection=standard"
export LDFLAGS="-Wl,-z,relro -Wl,-z,now"
# The plugins come from the Debian package, so paths and options have to match.
meson setup build --prefix=/usr --sbindir=sbin --libdir=lib/aarch64-linux-gnu \
    --sysconfdir=/etc --localstatedir=/var -Dbuildtype=debugoptimized -Dpolkit=strict \
    -Dintrospection=false -Dvapi=false -Dman=false -Dgtk_doc=false -Dbuiltin_plugins=false
ninja -C build src/ModemManager
strip -o "$TOP/out/modemmanager/ModemManager" build/src/ModemManager
echo "$MODEMMANAGER_VERSION" > "$TOP/out/modemmanager/version"
ls -l "$TOP/out/modemmanager"
