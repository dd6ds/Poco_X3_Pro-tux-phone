# shellcheck shell=bash disable=SC2034
# Shared helpers, sourced by the other scripts.
TOP="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WORK="$TOP/work"
DL="$WORK/dl"
DEBS="$TOP/out/kernel"
# shellcheck source=../versions.env
. "$TOP/versions.env"

log() { printf '\033[1;32m==>\033[0m %s\n' "$*"; }
die() { printf '\033[1;31mERROR:\033[0m %s\n' "$*" >&2; exit 1; }

# fetch URL FILE SHA512
fetch() {
    mkdir -p "$(dirname "$2")"
    if [ ! -s "$2" ]; then
        log "Downloading $1"
        curl -fL --retry 5 --retry-all-errors -o "$2.part" "$1"
        mv "$2.part" "$2"
    fi
    echo "$3  $2" | sha512sum -c - >/dev/null || { mv "$2" "$2.bad"; die "Checksum mismatch: $1"; }
}
