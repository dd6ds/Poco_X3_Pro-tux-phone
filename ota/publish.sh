#!/bin/bash
# Copy the update files of a signed build into the update channel.
# Runs in GitHub Actions and has no access to the key: it only publishes what
# ota/sign.sh has signed. The list of checksums comes last, phones do not see
# the update before that.
set -euo pipefail
cd "$(dirname "$0")/.."
. scripts/common.sh
. ota/config.sh
[ "$GITHUB_REPOSITORY" = "$OTA_REPO" ] || die "OTA_REPO in ota/config.sh is $OTA_REPO"
key=$PWD/ota/public.gpg feed=$PWD/ota/feed
verify() { gpgv --keyring "$key" "$1/SHA256SUMS.gpg" "$1/SHA256SUMS"; }
verify "$feed"
version=$(ota_version "$feed/SHA256SUMS") || die "Not a list of update files"
build=$(cat "$feed/build")
[[ $build =~ ^vayu-[0-9]+$ ]] || die "Invalid ota/feed/build"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

if gh release view "$OTA_TAG" -R "$OTA_REPO" >/dev/null 2>&1; then
    mkdir "$tmp/old"
    if gh release download "$OTA_TAG" -R "$OTA_REPO" -D "$tmp/old" -p SHA256SUMS -p SHA256SUMS.gpg 2>/dev/null; then
        verify "$tmp/old"
        old=$(ota_version "$tmp/old/SHA256SUMS")
        if cmp -s "$tmp/old/SHA256SUMS" "$feed/SHA256SUMS"; then log "$version is already published"; exit 0; fi
        [[ $version > $old ]] || die "$version is not newer than $old"
    fi
else
    gh release create "$OTA_TAG" -R "$OTA_REPO" --prerelease --title "Tuxphone vayu updates" \
        --notes "Signed update channel for the POCO X3 Pro. The phone downloads these files by itself, do not flash them."
fi

mkdir "$tmp/new"
cd "$tmp/new"
mapfile -t files < <(ota_files "$version")
for f in "${files[@]}"; do gh release download "$build" -R "$OTA_REPO" -p "$f"; done
sha256sum -c "$feed/SHA256SUMS"
gh release upload "$OTA_TAG" -R "$OTA_REPO" --clobber "${files[@]}"
gh release upload "$OTA_TAG" -R "$OTA_REPO" --clobber "$feed/SHA256SUMS" "$feed/SHA256SUMS.gpg" "$key"

# Check what phones really get.
mkdir "$tmp/check"
cd "$tmp/check"
for f in SHA256SUMS SHA256SUMS.gpg; do
    curl -fsSL --proto '=https' --retry 5 --retry-all-errors -O "$OTA_FEED/$f"
    cmp "$f" "$feed/$f"
done
verify "$tmp/check"
for f in "${files[@]}"; do curl -fsSIL --retry 5 -o /dev/null "$OTA_FEED/$f"; done
log "Published $version"
