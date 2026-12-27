#!/bin/bash
# Create the key that signs updates. Run once, on your own computer.
#
#   ota/setup-key.sh
#
# The private key stays in ~/.config/tuxphone-vayu, protected by a password you
# choose. Only the public key goes into the repository and into the image.
# Phones accept nothing that is not signed with this key: without it they have
# to be flashed again, which erases them. So keep the backup.
set -euo pipefail
umask 077
cd "$(dirname "$0")/.."
. scripts/common.sh
home=${XDG_CONFIG_HOME:-$HOME/.config}/tuxphone-vayu
export GNUPGHOME=$home/gnupg
command -v gpg >/dev/null || die "gpg not found (sudo apt install gnupg)"
if [ -t 0 ]; then GPG_TTY=$(tty); export GPG_TTY; fi
trap 'gpgconf --kill gpg-agent || true' EXIT

name="Tuxphone vayu Updates"
if gpg --batch --list-secret-keys "=$name" >/dev/null 2>&1; then
    log "The key exists already, it is not changed"
elif [ -e ota/public.gpg ]; then
    die "ota/public.gpg exists, but its private key is not on this computer. Restore it:
       mkdir -p -m 700 '$GNUPGHOME' && GNUPGHOME='$GNUPGHOME' gpg --import YOUR-BACKUP.asc"
else
    mkdir -p "$GNUPGHOME"
    log "Choose a password for the key and write it down. It is needed for every update."
    gpg --quick-generate-key "$name" ed25519 sign never
fi
fpr=$(gpg --batch --with-colons --list-secret-keys "=$name" | awk -F: '$1 == "fpr" {print $10; exit}')
[[ $fpr =~ ^[0-9A-F]{40}$ ]] || die "No usable key"

if [ ! -s "$home/backup-key.asc" ]; then
    log "Backup of the key, it is asked for the same password again"
    gpg --armor --output "$home/backup-key.asc.new" --export-secret-keys "$fpr"
    # Without a password anybody with the file could sign updates.
    if ! gpg --batch --list-packets "$home/backup-key.asc.new" 2>/dev/null | grep "protected\]" >/dev/null; then
        rm "$home/backup-key.asc.new"
        die "The key has no password. Remove $home and start again."
    fi
    mv "$home/backup-key.asc.new" "$home/backup-key.asc"
fi
gpg --batch --yes --export "$fpr" > ota/public.gpg.new
[ -s ota/public.gpg.new ] || die "Export of the public key failed"
if [ -e ota/public.gpg ] && ! cmp -s ota/public.gpg.new ota/public.gpg; then
    rm ota/public.gpg.new
    die "ota/public.gpg belongs to another key. Phones only trust that one, nothing was changed."
fi
mv ota/public.gpg.new ota/public.gpg
chmod 644 ota/public.gpg

echo
echo "Fingerprint:  $fpr"
echo "Public key:   ota/public.gpg   (goes into the repository)"
echo "Backup:       $home/backup-key.asc"
echo
echo "Copy the backup to a USB stick NOW and keep the password somewhere else."
echo "Never put the backup into the repository, a cloud or a chat."
