#!/bin/bash
# Device tree fixes for vayu that are not in the sm8150 tree.
# Findings from noobed-max/vayu-debian-mainline-linux (GPL-2.0), docs/hardware-notes.md.
set -euo pipefail
dtb=$1
ph() { fdtget -t x "$dtb" "$1" phandle; }

# Working "reboot bootloader" / "reboot recovery"
pon=/soc@0/spmi@c440000/pmic@0/pon@800
fdtput -t u "$dtb" $pon mode-bootloader 2
fdtput -t u "$dtb" $pon mode-recovery 1

# UFS: missing interconnect votes and Rate B cause link errors under load.
ufs=/soc@0/ufshc@1d84000
if ! fdtget "$dtb" $ufs interconnects >/dev/null 2>&1; then
    a1=$(ph /soc@0/interconnect@16e0000); mc=$(ph /soc@0/interconnect@163a000)
    gem=$(ph /soc@0/interconnect@9680000); cn=$(ph /soc@0/interconnect@1500000)
    fdtput -t x "$dtb" $ufs interconnects "$a1" 3 0 "$mc" 1 0 "$gem" 0 0 "$cn" 2f 0
    fdtput -t s "$dtb" $ufs interconnect-names ufs-ddr cpu-ufs
fi
fdtput -t s "$dtb" $ufs limit-gear-rate rate-a

# Microphones: the codec's MCLK is only switched on where the routing asks for
# it. No playback path uses the codec here, so without this it stays off and
# recordings are digital silence.
fdtput -t s "$dtb" /sound audio-routing \
    RX_BIAS MCLK \
    AMIC1 MCLK AMIC1 "MIC BIAS1" \
    AMIC3 MCLK AMIC3 "MIC BIAS3" \
    AMIC4 MCLK AMIC4 "MIC BIAS1"

# Headphone jack: playback link to the codec (SLIMBUS_0_RX = 2, AIF1_PB = 0),
# a copy of the capture link (SLIMBUS_0_TX = 3, AIF1_CAP = 1). It has to come
# last: the order of the links sets the PCM numbers. fdtput would put it first.
dtc -q -I dtb -O dts "$dtb" | awk '
    /slimcap-dai-link \{/ { copy = 1 }
    { print }
    copy {
        gsub(/slimcap-dai-link/, "slim-dai-link"); gsub(/SLIM Capture/, "SLIM Playback")
        gsub(/ 0x03>/, " 0x02>"); gsub(/ 0x01>/, " 0x00>")
        block = block $0 "\n"
        depth += gsub(/\{/, "{") - gsub(/\}/, "}")
        if (depth == 0) { printf "\n%s", block; copy = 0 }
    }' | dtc -q -I dts -O dtb -o "$dtb.new" -
[ "$(fdtget -t x "$dtb.new" /sound/slim-dai-link/cpu sound-dai | cut -d' ' -f2)" = 2 ]
[ "$(fdtget -t x "$dtb.new" /sound/slim-dai-link/codec sound-dai | cut -d' ' -f2)" = 0 ]
[ "$(fdtget -l "$dtb.new" /sound | tail -1)" = slim-dai-link ]
mv "$dtb.new" "$dtb"
