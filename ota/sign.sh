#!/bin/bash
# Release a finished build as an update. Run on the computer with the key.
#
#   ota/sign.sh BUILD       BUILD is the number of the release vayu-BUILD
#
# Signs the checksums of the update files and commits them. After "git push"
# the workflow "Publish update" copies the files into the update channel.
# Every phone gets the update then, so test the build first.
set -euo pipefail
cd "$(dirname "$0")/.."
. scripts/common.sh
. ota/config.sh
build=${1:-}
[[ $build =~ ^[0-9]+$ ]] || { sed -n '2,8p' "$0"; exit 2; }
export GNUPGHOME=${XDG_CONFIG_HOME:-$HOME/.config}/tuxphone-vayu/gnupg
[ -d "$GNUPGHOME" ] && [ -s ota/public.gpg ] || die "No key, run ota/setup-key.sh first"
if [ -t 0 ]; then GPG_TTY=$(tty); export GPG_TTY; fi
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"; gpgconf --kill gpg-agent || true' EXIT
fpr=$(gpg --batch --show-keys --with-colons ota/public.gpg | awk -F: '$1 == "fpr" {print $10; exit}')
gpg --batch --list-secret-keys "$fpr" >/dev/null 2>&1 || die "The private key for ota/public.gpg is not on this computer"

log "Build vayu-$build"
curl -fsSL --proto '=https' --retry 3 -o "$tmp/all" \
    "https://github.com/$OTA_REPO/releases/download/vayu-$build/SHA256SUMS" || die "No release vayu-$build"
version=$(sed -nE 's/^[0-9a-f]{64}  Tuxphone_([0-9]{14})\.usr\.raw\.xz$/\1/p' "$tmp/all")
[[ $version =~ ^[0-9]{14}$ ]] || die "vayu-$build has no update files"
ota_files "$version" | while read -r f; do grep -E "^[0-9a-f]{64}  ${f//./\\.}$" "$tmp/all"; done > "$tmp/SHA256SUMS"
[ "$(ota_version "$tmp/SHA256SUMS")" = "$version" ] || die "The list of files in vayu-$build is incomplete"

# The build has to come from a commit in this repository.
git fetch -q origin "refs/tags/vayu-$build"
commit=$(git rev-parse "FETCH_HEAD^{commit}")
git merge-base --is-ancestor "$commit" HEAD || die "vayu-$build was not built from this branch (commit $commit)"
git show "$commit:ota/public.gpg" 2>/dev/null | cmp -s - ota/public.gpg ||
    die "vayu-$build was built without this key, phones with it could not be updated any more"
if [ -e ota/feed/SHA256SUMS ]; then
    old=$(ota_version ota/feed/SHA256SUMS) || die "ota/feed/SHA256SUMS is damaged"
    [[ $version > $old ]] || die "Version $version is not newer than the published one ($old)"
fi

echo
echo "  Version   $version"
echo "  Source    $(git log -1 --format='%h %s' "$commit")"
sed 's/^/  /' "$tmp/SHA256SUMS"
echo
echo "All phones with this channel will be offered this update."
read -r -p "Type 'yes' to sign it: " ok
[ "$ok" = yes ] || die "Aborted, nothing was signed"

gpg --local-user "$fpr" --detach-sign --output "$tmp/SHA256SUMS.gpg" "$tmp/SHA256SUMS"
gpgv --keyring "$PWD/ota/public.gpg" "$tmp/SHA256SUMS.gpg" "$tmp/SHA256SUMS" 2>/dev/null || die "Bad signature"
mkdir -p ota/feed
install -m644 "$tmp/SHA256SUMS" "$tmp/SHA256SUMS.gpg" ota/feed/
echo "vayu-$build" > ota/feed/build
git add ota/feed
git commit -q -m "Release update $version (vayu-$build)" -- ota/feed
log "Signed. Publish it with: git push"
