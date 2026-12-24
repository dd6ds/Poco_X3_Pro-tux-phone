# Tuxphone for the Xiaomi POCO X3 Pro (vayu)

🇩🇪 [Deutsche Version](README.de.md)

Unofficial port of [Tuxphone](https://github.com/LiohMoeller/Tuxphone) (immutable Debian Sid with
KDE Plasma Mobile) to the **Xiaomi POCO X3 Pro** (`vayu` / `bhima`, Snapdragon 860 / SM8150).

> ⚠️ **Experimental, never started on a real phone so far.** See [Status](#status).
> **Flashing erases all data on the phone.** Keep the MIUI fastboot ROM at hand to go back.

## What is different from the official devices

| | Tuxphone (OnePlus 6, Pixel 3a) | This port |
|---|---|---|
| Boot | U-Boot → systemd-boot → UKI | stock bootloader → Android boot image with the same kernel and initrd |
| Kernel | BengalOS packages | `v7.0.0-sm8150` (postmarketOS/Nura tree) + patches |
| Firmware | extracted from Android partitions | `firmware-xiaomi-vayu`, part of the image |
| `/usr` | EROFS + dm-verity, signature checked | EROFS + dm-verity, root hash pinned in the boot image |
| Updates | signed OTA, A/B, rollback | **none**, flash a new build (erases data) |

The disk image lives in `userdata`. In the initrd, `tuxphone-userdata.service` attaches it as a loop
device; from there on it is standard systemd: verity → `/usr`, `systemd-repart` creates `/` and `/home`.
Boot image and userdata image of one build belong together.

## Build with GitHub Actions

1. Push this folder to a **public** GitHub repository (free arm64 runners).
2. **Actions → "Build Tuxphone (POCO X3 Pro / vayu)" → Run workflow**.
3. The result is a pre-release `vayu-<number>` and the artifact `tuxphone-vayu` (5 days).

The kernel is cached and only rebuilt when `kernel/`, `scripts/` or `versions.env` change.

## Build locally

```bash
./build.sh kernel    # amd64 or arm64
./build.sh image     # arm64 only (Tuxphone builds natively)
```

Needs Docker and about 40 GB of free disk space.

## Flash

Unlocked bootloader required. Put all files of one build into one folder.

```bash
./flash.sh --detect-panel          # optional, while Android with adb is running
# phone off, hold Volume down + Power, connect USB
./flash.sh --panel tianma --try    # first test: boot partition stays untouched
./flash.sh --panel tianma --boot-only   # it works: write the boot image
```

`--try` still erases `dtbo` and `userdata`. Black screen: probably the other panel,
`./flash.sh --panel huaxing --boot-only`.

### If it does not start

`./flash.sh --panel <panel> --boot-only --debug` shows all boot messages on the display.
Take a photo or video of the last lines.

### Back to Android

Flash the MIUI fastboot ROM for vayu with `flash_all.sh`; it restores `boot`, `dtbo` and `userdata`.
Do not use `flash_all_lock.sh`.

## Status

Tested without a phone:

- patches and mkosi configuration: Tuxphone's `prepare.sh` runs through, mkosi accepts the result
- boot chain in QEMU (x86, systemd 255): 4K disk → `userdata` → loop → verity → first partitioning →
  `/` and `/home`, second start, manipulated `/usr` is rejected
- boot image: byte-identical to `mkbootimg`
- generic kernel options against Linux 7.0

Not tested: the full image build and everything on the phone. Known limits of the mainline kernel on
vayu: modem (calls, SMS, data) unreliable, no cameras. Audio, Bluetooth, sensors and suspend: open.
The charger driver stops at 4.02 V (about 72 %).

## Layout

| Path | Content |
|---|---|
| `versions.env` | pinned versions and checksums |
| `kernel/` | config, fragment, patches |
| `tuxphone/0001-add-sm8150-vayu.patch` | changes to Tuxphone's scripts |
| `tuxphone/devices/sm8150/` | device profile, initrd service, `make-boot.py` |

## Credits

[Tuxphone](https://github.com/LiohMoeller/Tuxphone) (Lioh Möller),
[BengalOS](https://salsa.debian.org/BengalOS-team/bengalos-recipes),
postmarketOS/Nura vayu port (Arseniy Velikanov, Ali Nasrullayev): kernel config, patches, firmware, audio profile,
[noobed-max/vayu-debian-mainline-linux](https://github.com/noobed-max/vayu-debian-mainline-linux) (GPL-2.0): patches 0100, 0202, 0203 and device tree fixes.
The firmware is proprietary and is only downloaded at build time.
