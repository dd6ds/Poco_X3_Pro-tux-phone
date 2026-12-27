# shellcheck shell=bash disable=SC2034
# Update channel, sourced by the other scripts. The feed address is built into
# the image: phones only look there. Change OTA_REPO in a fork.
OTA_REPO=dd6ds/Poco_X3_Pro-tux-phone
OTA_TAG=ota-plasma-sm8150
OTA_FEED=https://github.com/$OTA_REPO/releases/download/$OTA_TAG
OTA_SUFFIXES=(usr.raw usr-verity.raw usr-verity-sig.raw efi)

# The files of one version, in the order of the signed list
ota_files() { printf "Tuxphone_$1.%s.xz\n" "${OTA_SUFFIXES[@]}"; }

# ota_version LIST: the version in a list of checksums. Fails unless the list
# has exactly the four files of one version.
ota_version() {
    local v
    v=$(sed -nE 's/^[0-9a-f]{64}  Tuxphone_([0-9]{14})\.usr\.raw\.xz$/\1/p' "$1")
    [[ $v =~ ^[0-9]{14}$ ]] || return 1
    sed -E 's/^[0-9a-f]{64}  //' "$1" | cmp -s - <(ota_files "$v") || return 1
    echo "$v"
}
