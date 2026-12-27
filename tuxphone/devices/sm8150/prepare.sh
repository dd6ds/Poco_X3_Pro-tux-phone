#!/bin/bash
# Called at the end of Tuxphone's prepare.sh: turn the SDM845 policy into one
# for the POCO X3 Pro (own kernel, own firmware, no UEFI).
#   prepare.sh MKOSI_CONF_DIR
# Expects devices/sm8150/debs/linux-image-*.deb and devices/sm8150/firmware/.
set -Eeuo pipefail
trap 'echo "sm8150/prepare.sh: failed at line $LINENO" >&2' ERR
here="$(cd "$(dirname "$0")" && pwd)"
cd "$1"

# --- kernel -----------------------------------------------------------------
deb=$(ls "$here"/debs/linux-image-*.deb)
test -f "$deb"
kernel=$(dpkg-deb -f "$deb" Package)
[[ $kernel == linux-image-*-vayu ]]
mkdir -p mkosi.packages
cp "$deb" mkosi.packages/
profile=mkosi.profiles/device-sm8150
sed -i "s/^        @KERNEL@$/        $kernel/" "$profile/mkosi.conf"
grep -qx "        $kernel" "$profile/mkosi.conf"

# --- packages ---------------------------------------------------------------
# The firmware is known and ships in the image. No extraction from Android
# partitions, no BengalOS firmware package (it does not cover SM8150).
qcom=mkosi.profiles/device-qcom/mkosi.conf
for pkg in droid-juicer bengalos-firmware-qcom make-dynpart-mappings; do
    grep -qx "        $pkg" "$qcom"
    sed -i "/^        $pkg\$/d" "$qcom"
done

# --- firmware + audio profile -----------------------------------------------
fw=$here/firmware
src=$fw/qcom/sm8150/xiaomi/vayu
root=$profile/mkosi.extra/usr
dst=$root/lib/firmware/qcom/sm8150/Xiaomi/vayu   # path used by the device tree
install -d "$dst" "$root/lib/firmware/novatek" "$root/lib/firmware/ath10k/WCN3990/hw1.0"
install -m644 "$src"/adsp* "$src"/cdsp* "$src"/modem* "$src"/a640_zap.mbn "$src"/wlanmdsp.mbn "$src"/ipa_fws.mbn "$dst/"
install -m644 "$fw"/novatek/j20s_novatek_ts* "$root/lib/firmware/novatek/"
# linux-firmware's ath10k firmware crashes on this phone, use the vendor one.
install -m644 "$fw"/ath10k/WCN3990/hw1.0/{board-2,firmware-5}.bin \
    "$root/lib/firmware/ath10k/WCN3990/hw1.0/"
install -Dm644 "$here/ucm/HiFi.conf" "$root/share/alsa/ucm2/Xiaomi/vayu/HiFi.conf"
install -Dm644 "$here/ucm/vayu.conf" "$root/share/alsa/ucm2/conf.d/sm8150/Xiaomi POCO X3 Pro.conf"
# With UEFI (U-Boot) the kernel names the sound card after the SMBIOS data.
install -Dm644 "$here/ucm/vayu.conf" "$root/share/alsa/ucm2/conf.d/sm8150/xiaomi-XiaomiPOCOX3Pro.conf"
install -Dm644 "$here/60-vayu-audio.conf" "$root/share/wireplumber/wireplumber.conf.d/60-vayu-audio.conf"
# Cameras: tuning files, camera app with video fixes and 720p as its default
install -d "$root/share/libcamera/ipa/softisp"
install -m644 "$here/ov8856.yaml" "$here/imx582.yaml" "$root/share/libcamera/ipa/softisp/"
install -Dm755 "$here/plasma-camera/plasma-camera" "$root/libexec/vayu-camera/plasma-camera"
install -Dm644 "$here/plasma-camera/version" "$root/libexec/vayu-camera/version"
install -Dm755 "$here/plasma-camera.chroot" "$profile/mkosi.postinst.d/050-vayu-camera.chroot"
install -Dm644 "$here/plasmacamerarc" "$root/lib/tuxphone/settings-policy/plasmacamerarc"
# Call audio: own service instead of q6voiced, which does not set up the mixer.
install -Dm755 "$here/vayu-call-audio" "$root/libexec/vayu-call-audio"
install -Dm644 "$here/vayu-call-audio.service" "$root/lib/systemd/user/vayu-call-audio.service"
install -d "$root/lib/systemd/user/default.target.wants" "$root/lib/systemd/system/q6voiced.service.d"
ln -s ../vayu-call-audio.service "$root/lib/systemd/user/default.target.wants/vayu-call-audio.service"
printf '[Unit]\nConditionFirmware=!device-tree-compatible(qcom,sm8150)\n' \
    >"$root/lib/systemd/system/q6voiced.service.d/sm8150.conf"
# ModemManager that sends the PIN to the right SIM slot, see modemmanager/
install -Dm755 "$here/modemmanager/ModemManager" "$root/libexec/vayu-modemmanager/ModemManager"
install -Dm644 "$here/modemmanager/version" "$root/libexec/vayu-modemmanager/version"
install -Dm755 "$here/modemmanager.chroot" "$profile/mkosi.postinst.d/050-vayu-modemmanager.chroot"
# rmtfs uses the modem partitions, not a directory.
install -d "$root/lib/systemd/system/rmtfs-dir.service.d"
printf '[Unit]\nConditionFirmware=!device-tree-compatible(qcom,sm8150)\n' \
    >"$root/lib/systemd/system/rmtfs-dir.service.d/sm8150.conf"

# --- initrd -----------------------------------------------------------------
initrd=mkosi.initrd.conf
cp -a "$here/initrd/." "$initrd/mkosi.extra/"
chmod 755 "$initrd/mkosi.extra/usr/lib/tuxphone/attach-userdata"
ifw=$initrd/mkosi.extra/usr/lib/firmware
install -Dm644 "$src/a640_zap.mbn" "$ifw/qcom/sm8150/Xiaomi/vayu/a640_zap.mbn"
install -d "$ifw/novatek"
install -m644 "$fw"/novatek/j20s_novatek_ts* "$ifw/novatek/"
install -m755 "$here/prune-firmware.chroot" "$initrd/mkosi.postinst.d/050-vayu-firmware.chroot"

# --- GPU -------------------------------------------------------------------
install -Dm755 "$here/gpu-workaround.chroot" "$profile/mkosi.postinst.d/050-vayu-gpu.chroot"

# --- package audit ----------------------------------------------------------
tux=mkosi.profiles/tuxphone
echo "$kernel|https://gitlab.postmarketos.org/soc/qualcomm-sm8150/linux|POCO X3 Pro device tree, panel and touch drivers|Debian kernel supports vayu" \
    >>"$tux/mkosi.extra/usr/lib/tuxphone/package-exceptions"
hook=$tux/mkosi.postinst.d/096-tuxupdate.chroot
grep -q 'bengalos-kernel-sdm845 2>/dev/null' "$hook"
sed -i "s/bengalos-kernel-sdm845 2>/$kernel 2>/" "$hook"

# --- device trees for make-boot.py ------------------------------------------
mkdir -p "$here/dtb"
tmp=$(mktemp -d)
dpkg-deb -x "$deb" "$tmp"
for panel in huaxing tianma; do
    found=$(find "$tmp" -name "sm8150-xiaomi-vayu-$panel.dtb")
    test -f "$found"
    cp "$found" "$here/dtb/$panel.dtb"
    "$here/fix-dtb.sh" "$here/dtb/$panel.dtb"
done
rm -r "${tmp:?}"
echo "sm8150: $kernel, firmware and initrd prepared"
