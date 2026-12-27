# Tuxphone for the Xiaomi POCO X3 Pro (vayu)

🇩🇪 [Deutsche Version](README.de.md)

Unofficial port of [Tuxphone](https://github.com/LiohMoeller/Tuxphone) (immutable Debian Sid with
KDE Plasma Mobile) to the **Xiaomi POCO X3 Pro** (`vayu` / `bhima`, Snapdragon 860 / SM8150).

> ⚠️ **Experimental, tested on a single phone.** See [Status](#status).
> **Flashing erases all data on the phone.** Keep the MIUI fastboot ROM at hand to go back.

## What is different from the official devices

| | Tuxphone (OnePlus 6, Pixel 3a) | This port |
|---|---|---|
| Boot | U-Boot → systemd-boot → UKI | the same, U-Boot for this device is part of the build |
| Kernel | BengalOS packages | `v7.0.0-sm8150` (postmarketOS/Nura tree) + patches |
| Firmware | extracted from Android partitions | `firmware-xiaomi-vayu`, part of the image |
| `/usr` | EROFS + dm-verity, signature checked | the same |
| Updates | signed OTA, A/B, rollback | the same, own channel and own key (see [Updates](#updates)) |

The stock bootloader starts U-Boot from the `boot` partition. U-Boot finds the system image in `userdata` and
starts systemd-boot from there. The kernel (UKI) contains the device trees of both displays and takes the one
U-Boot is running with. So only the U-Boot image depends on the panel.
The boot menu is shown for 5 seconds. Hold volume down during the start for the menu of U-Boot.

## Build with GitHub Actions

1. Push this folder to a **public** GitHub repository (free arm64 runners).
2. **Actions → "Build Tuxphone (POCO X3 Pro / vayu)" → Run workflow**.
3. The result is a pre-release `vayu-<number>` and the artifact `tuxphone-vayu` (5 days).

The kernel is cached and only rebuilt when `kernel/`, `scripts/` or `versions.env` change.

## Build locally

```bash
./build.sh kernel    # amd64 or arm64
./build.sh uboot     # amd64 or arm64, after the kernel
./build.sh image     # arm64 only (Tuxphone builds natively)
```

Needs Docker and about 40 GB of free disk space.

## Updates

There are two slots for the system. An update goes into the free one, the data stays. If the new version fails to
start three times, the phone takes the old one again. It checks every update with the key `ota/public.gpg` in the
image. The private key is **only on your own computer**, GitHub cannot sign anything.

```bash
ota/setup-key.sh     # once: create the key, copy the backup to a USB stick
git add ota/public.gpg && git commit -m "Key for updates" && git push
```

Build after that. Builds without `ota/public.gpg` do not look for updates. Release a tested build:

```bash
ota/sign.sh 9        # sign the build vayu-9
git push             # the workflow "Publish update" publishes it
```

Install it on the phone with the app "Tuxphone Update" or with `updatectl update` in a terminal, then restart.
Without the private key there are no more updates, only flashing again. In a fork change `OTA_REPO` in
`ota/config.sh` first.

## Flash

Unlocked bootloader required. Put all files of one build into one folder.

```bash
./flash.sh --detect-panel          # optional, while Android with adb is running
# phone off, hold Volume down + Power, connect USB
./flash.sh --panel tianma --try    # first test: boot partition stays untouched
./flash.sh --panel tianma --boot-only   # it works: write U-Boot
```

`--try` still erases `dtbo` and `userdata`. Black screen: probably the other panel,
`./flash.sh --panel huaxing --boot-only`.

### If it does not start

Choose "Verbose Boot" in the boot menu (volume keys, confirm with power) to see all boot messages.
Take a photo or video of the last lines.

### Back to Android

Flash the MIUI fastboot ROM for vayu with `flash_all.sh`; it restores `boot`, `dtbo` and `userdata`.
Do not use `flash_all_lock.sh`.

## Status

Tested on one phone (Tianma panel) on 25 December 2026:

| Works | Partly | Does not work |
|---|---|---|
| boot, display, touch, SD card | microphone: bottom mic, left channel only | front, macro and depth camera |
| Wi-Fi | | |
| speakers, headphone jack | video in the browser: drawn by the CPU, uses more battery | |
| flashlight, Bluetooth audio | main and ultra wide camera: photos and video, colours not calibrated | |
| lock screen | calls: no echo cancellation, no volume keys, not over Bluetooth, screen stays on at the ear | |
| SMS, mobile data (LTE), calls | | |

Shell and lock screen used to freeze because of GPU hangs. `FD_MESA_DEBUG=sysmem` avoids that.
It is not enough for video in the browser, so Qt WebEngine runs with `--disable-gpu`.

> ⚠️ **Do not rely on this phone for emergency calls.** They are not tested.

Not tested: emergency calls, sensors, suspend, Huaxing panel, a second SIM.
The charger stops at 4.30 V, Xiaomi goes to 4.45 V. The hardware's temperature limits are on. The Wi-Fi address may change after a reboot.

### Mobile data

Enter the SIM PIN on the phone, then create the connection once. Take the APN of your provider:

```bash
sudo nmcli con add type gsm ifname '*' con-name mobile apn internet \
    gsm.home-only yes gsm.pin-flags 4 gsm.password-flags 4
```

`home-only` keeps it off while roaming. Without the two flags a second PIN dialog covers the first one.

### Modem problems that are solved here

- Networking froze as soon as the data interface came up: channel and endpoint were swapped in the
  IPA v4.1 driver (patch 0302).
- Modem crash `rflm_qlnk_ls_retry_cnt < 2` after a few seconds: `fw_devlink.sync_state=timeout` on the
  kernel command line. [MyeOS](https://github.com/privacyportalUK/myeos-gm1920) describes both.
- "QMI protocol error" when unlocking the SIM: ModemManager sends the PIN to slot 1, the first tray is
  slot 2. Patched daemon in `modemmanager/`.
- Calls without sound: q6voice driver (patches 0399 to 0419) and the service `vayu-call-audio`.

### Cameras

| Camera | Sensor | Patches |
|---|---|---|
| main, 12 MP (48 MP binned) | IMX582 | 0503 to 0505, driver by Luca Weiss for the Fairphone 4 |
| ultra wide, 8 MP | OV8856 | 0500 to 0502 |

libcamera computes the image on the GPU, without Xiaomi's processing. It has no autofocus either, so the camera
app moves the lens of the main camera itself: when the scene changes, and where you tap. The ultra wide
camera has a fixed focus.
Video is encoded by the CPU. Debian's camera app records too slowly, sideways and stretched, so the image
has a patched one (`plasma-camera/`), if Debian still has the same version. 720p is the default.

### Boot problems that are solved here

- "Booting OKAY", then back in fastboot: ABL cannot apply Android's `dtbo`. `flash.sh` erases it.
- U-Boot stopped without a message: it looks up regulators by name and both PMICs had an `ldo1` (patch 0601).
- The kernel did not find its initrd: ABL passes on the empty ramdisk of the U-Boot image (`uboot/`).

## Layout

| Path | Content |
|---|---|
| `versions.env` | pinned versions and checksums |
| `kernel/` | config, fragment, patches |
| `modemmanager/` | patch for the SIM slot |
| `plasma-camera/` | patches for video recording and autofocus |
| `uboot/` | patch for U-Boot, packing it as an Android boot image |
| `ota/` | create the key, sign and publish updates |
| `tuxphone/0001-add-sm8150-vayu.patch` | changes to Tuxphone's scripts |
| `tuxphone/devices/sm8150/` | device profile, call audio |

## Credits

[Tuxphone](https://github.com/LiohMoeller/Tuxphone) (Lioh Möller),
[BengalOS](https://salsa.debian.org/BengalOS-team/bengalos-recipes),
postmarketOS "tauchgang": U-Boot for Qualcomm phones,
postmarketOS/Nura vayu port (Arseniy Velikanov, Ali Nasrullayev): kernel config, patches, firmware, audio profile,
[noobed-max/vayu-debian-mainline-linux](https://github.com/noobed-max/vayu-debian-mainline-linux) (GPL-2.0): patches 0100, 0202, 0203 and device tree fixes,
[Macieqowski/Linux-duo](https://github.com/Macieqowski/Linux-duo) (GPL-2.0): q6voice series for SM8150, based on the
driver by Stephan Gerhold and others, and the SM8150 camera part,
[sm6350-mainline](https://github.com/sm6350-mainline/linux) (GPL-2.0, Luca Weiss): IMX582 driver,
[MyeOS](https://github.com/privacyportalUK/myeos-gm1920): analysis of the modem crash.
The firmware is proprietary and is only downloaded at build time.

## Licence

GPL-2.0, see [LICENSE](LICENSE), unless a file says otherwise. The patches for the kernel, ModemManager,
plasma-camera and Tuxphone's scripts change other people's work: there the terms of the respective project apply.
