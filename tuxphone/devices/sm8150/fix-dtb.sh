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

# Call audio (q6voice): voice services of the audio DSP and the VoiceMMode1
# front end. Its link comes last as well, see above.
apr=/soc@0/remoteproc@17300000/glink-edge/apr
free_ph() {
    dtc -q -I dtb -O dts "$dtb" | sed -n 's/.*[^,]phandle = <\(0x[0-9a-f]*\)>;.*/\1/p' |
        while read -r n; do echo $((n + 1)); done | sort -n | tail -1
}
for svc in "9 qcom,q6mvm" "a qcom,q6cvs" "b qcom,q6cvp"; do
    node=$apr/apr-service@${svc% *}
    fdtput -c "$dtb" "$node"
    fdtput -t x "$dtb" "$node" reg "${svc% *}"
    fdtput -t s "$dtb" "$node" compatible "${svc#* }"
done
dais=$apr/apr-service@9/dais
fdtput -c "$dtb" $dais
fdtput -t s "$dtb" $dais compatible qcom,q6voice-dais
fdtput "$dtb" $dais qcom,cvd-v2.3
fdtput -t x "$dtb" $dais "#address-cells" 1
fdtput -t x "$dtb" $dais "#size-cells" 0
fdtput -t x "$dtb" $dais "#sound-dai-cells" 1
fdtput -t u "$dtb" $dais phandle "$(free_ph)"
fdtput -c "$dtb" $dais/dai@1
fdtput -t x "$dtb" $dais/dai@1 reg 1
dtc -q -I dtb -O dts "$dtb" | awk -v dais="0x$(ph $dais)" '
    { print }
    /slim-dai-link \{/ { copy = 1 }
    copy {
        depth += gsub(/\{/, "{") - gsub(/\}/, "}")
        if (depth == 0) {
            print "\n\t\tvoicemmode1-dai-link {\n\t\t\tlink-name = \"VoiceMMode1\";\n"
            print "\t\t\tcpu {\n\t\t\t\tsound-dai = <" dais " 0x01>;\n\t\t\t};\n\t\t};"
            copy = 0
        }
    }' | dtc -q -I dts -O dtb -o "$dtb.new" -
[ "$(fdtget -l "$dtb.new" /sound | tail -1)" = voicemmode1-dai-link ]
mv "$dtb.new" "$dtb"

# Modem data path (IPA 4.1). Disabled in the tree, but ModemManager only finds
# the modem with it. Same setup as sm8150-xiaomi-raphael.dts.
ipa=/soc@0/ipa@1e00000
fwmem=/reserved-memory/memory@98f00000
[ "$(fdtget -t x "$dtb" $fwmem reg)" = "0 98f00000 0 10000" ]
if ! ph $fwmem >/dev/null 2>&1; then
    fdtput -t u "$dtb" $fwmem phandle "$(free_ph)"
fi
fdtput -t x "$dtb" $ipa memory-region "$(ph $fwmem)"
fdtput -t s "$dtb" $ipa firmware-name qcom/sm8150/Xiaomi/vayu/ipa_fws.mbn
fdtput -t s "$dtb" $ipa qcom,gsi-loader self
fdtput -t s "$dtb" $ipa status okay
