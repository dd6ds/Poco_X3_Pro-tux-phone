#!/bin/bash
# Flash Tuxphone to a Xiaomi POCO X3 Pro (vayu) via fastboot.
#
#   ./flash.sh [options] [DIR]
#
#   --panel huaxing|tianma   display panel (default: detect via adb, else ask)
#   --detect-panel           only show the panel (Android/recovery with adb) and exit
#   --try                    start the boot image once from RAM, do not write boot
#   --boot-only              do not touch userdata (switch panel or debug image)
#   --debug                  use the boot image with verbose boot messages
#   -y, --yes                no confirmation
#
# DIR contains the files of ONE build (default: directory of this script).
# Boot image and userdata image of different builds do not work together.
#
# WARNING: erases ALL data on the phone, Android will not boot any more.
set -euo pipefail

PANEL=""; TRY=0; BOOT_ONLY=0; DEBUG=""; YES=0; DETECT=0
DIR="$(cd "$(dirname "$0")" && pwd)"
log()  { printf '\033[1;32m==>\033[0m %s\n' "$*"; }
die()  { printf '\033[1;31mERROR:\033[0m %s\n' "$*" >&2; exit 1; }

while [ $# -gt 0 ]; do
    case "$1" in
        --panel) PANEL="${2:-}"; shift ;;
        --detect-panel) DETECT=1 ;;
        --try) TRY=1 ;;
        --boot-only) BOOT_ONLY=1 ;;
        --debug) DEBUG="-debug" ;;
        -y|--yes) YES=1 ;;
        -h|--help) sed -n '2,17p' "$0"; exit 0 ;;
        -*) die "Unknown option $1" ;;
        *) DIR="$(cd "$1" && pwd)" ;;
    esac
    shift
done

detect_panel() {
    command -v adb >/dev/null || return 1
    [ "$(adb get-state 2>/dev/null)" ] || return 1
    case "$(adb shell cat /proc/cmdline 2>/dev/null || true)" in
        *huaxing*|*j20s_42_02_0b*) echo huaxing ;;
        *tianma*|*j20s_36_02_0a*)  echo tianma ;;
        *) return 1 ;;
    esac
}

if [ "$DETECT" = 1 ]; then
    detect_panel || die "Panel not detected. Boot Android or a recovery with adb enabled."
    exit 0
fi

command -v fastboot >/dev/null || die "fastboot not found (Mint/Debian: sudo apt install fastboot)"
if [ -z "$PANEL" ]; then
    if PANEL="$(detect_panel)"; then
        log "Panel: $PANEL"
        adb reboot bootloader
    else
        read -r -p "Display panel? 1) huaxing  2) tianma  (wrong choice = black screen, repeat with --boot-only): " c
        case "$c" in 1) PANEL=huaxing ;; 2) PANEL=tianma ;; *) die "Invalid choice" ;; esac
    fi
fi
case "$PANEL" in huaxing|tianma) ;; *) die "--panel must be huaxing or tianma" ;; esac

BOOT="$DIR/boot-vayu-$PANEL$DEBUG.img"
[ -f "$BOOT" ] || die "$BOOT not found. Build or download the images first (see README) and give their folder as argument."
[ -f "$DIR/SHA256SUMS" ] || die "$DIR/SHA256SUMS not found"
log "Checking checksums"
(cd "$DIR" && sha256sum --quiet --ignore-missing -c SHA256SUMS) || die "Checksums do not match"

IMG=""
if [ "$BOOT_ONLY" = 0 ]; then
    shopt -s nullglob
    # Large images come from a release in parts (.img.xz.part00, .part01, ...)
    xzs=("$DIR"/Tuxphone_*.img.xz)
    [ ${#xzs[@]} -gt 0 ] || xzs=("$DIR"/Tuxphone_*.img.xz.part[0-9][0-9])
    [ ${#xzs[@]} -gt 0 ] || die "No Tuxphone_*.img.xz in $DIR"
    IMG="${xzs[0]%.xz*}"
    for f in "${xzs[@]}"; do
        [ "${f%.xz*}" = "$IMG" ] || die "Images of several builds in $DIR"
    done
    [ ${#xzs[@]} = 1 ] || [ "${xzs[0]%.part00}" != "${xzs[0]}" ] || die "Images of several builds in $DIR"
    # Always unpack again: a leftover from an aborted run may be incomplete.
    log "Unpacking $(basename "${xzs[0]}")"
    cat "${xzs[@]}" | xz -dc > "$IMG.tmp" || die "Image is incomplete or damaged, download it again"
    mv "$IMG.tmp" "$IMG"
fi

log "Waiting for the phone in fastboot mode (Volume down + Power)"
n=0
until fastboot devices | grep -q fastboot; do
    n=$((n + 1)); [ $n -lt 60 ] || die "No phone found"
    sleep 1
done
[ "$(fastboot devices | grep -c fastboot)" = 1 ] || die "More than one phone in fastboot mode"
product="$(fastboot getvar product 2>&1 | awk '/^product:/ {print $2}')"
case "$product" in vayu|bhima) ;; *) die "Not a POCO X3 Pro (product='$product')" ;; esac
unlocked="$(fastboot getvar unlocked 2>&1 | awk '/^unlocked:/ {print $2}')"
[ "$unlocked" = yes ] || die "Bootloader is locked"

echo
echo "  dtbo      erase (Android overlays break the mainline kernel)"
if [ "$TRY" = 1 ]; then echo "  boot      unchanged, $(basename "$BOOT") is started once from RAM"
else echo "  boot      $(basename "$BOOT")"; fi
if [ "$BOOT_ONLY" = 1 ]; then echo "  userdata  unchanged"
else echo "  userdata  $(basename "$IMG")   ALL DATA WILL BE ERASED"; fi
echo
if [ "$YES" = 0 ]; then
    read -r -p "Type 'yes' to continue: " ok
    [ "$ok" = yes ] || die "Aborted, nothing was changed"
fi

fastboot erase dtbo
[ "$BOOT_ONLY" = 1 ] || fastboot flash userdata "$IMG"
if [ "$TRY" = 1 ]; then
    fastboot boot "$BOOT"
else
    fastboot flash boot "$BOOT"
    fastboot reboot
fi
log "Done. The first boot sets up the partitions and takes longer."
