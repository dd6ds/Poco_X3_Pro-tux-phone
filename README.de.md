# Tuxphone für das Xiaomi POCO X3 Pro (vayu)

🇬🇧 [English version](README.md)

Inoffizielle Portierung von [Tuxphone](https://github.com/LiohMoeller/Tuxphone) (unveränderliches
Debian Sid mit KDE Plasma Mobile) auf das **Xiaomi POCO X3 Pro** (`vayu` / `bhima`, Snapdragon 860 / SM8150).

> ⚠️ **Experimentell, bisher noch nie auf einem echten Telefon gestartet.** Siehe [Stand](#stand).
> **Das Flashen löscht alle Daten auf dem Telefon.** Für den Rückweg die MIUI-Fastboot-ROM bereithalten.

## Unterschiede zu den offiziellen Geräten

| | Tuxphone (OnePlus 6, Pixel 3a) | Diese Portierung |
|---|---|---|
| Start | U-Boot → systemd-boot → UKI | Original-Bootloader → Android-Boot-Image mit demselben Kernel und initrd |
| Kernel | BengalOS-Pakete | `v7.0.0-sm8150` (postmarketOS/Nura) + Patches |
| Firmware | wird aus den Android-Partitionen geholt | `firmware-xiaomi-vayu`, im Image enthalten |
| `/usr` | EROFS + dm-verity, Signatur geprüft | EROFS + dm-verity, Root-Hash fest im Boot-Image |
| Updates | signiertes OTA, A/B, Rollback | **keine**, neuen Build flashen (löscht Daten) |

Das Systemabbild liegt in `userdata`. Im initrd bindet `tuxphone-userdata.service` es als Loop-Gerät ein,
danach übernimmt normales systemd: verity → `/usr`, `systemd-repart` legt `/` und `/home` an.
Boot-Image und userdata-Image eines Builds gehören zusammen.

## Bauen mit GitHub Actions

1. Diesen Ordner in ein **öffentliches** GitHub-Repository pushen (kostenlose arm64-Runner).
2. **Actions → "Build Tuxphone (POCO X3 Pro / vayu)" → Run workflow**.
3. Ergebnis: Vorabversion `vayu-<Nummer>` und das Artefakt `tuxphone-vayu` (5 Tage).

Der Kernel wird zwischengespeichert und nur neu gebaut, wenn sich `kernel/`, `scripts/` oder `versions.env` ändern.

## Lokal bauen

```bash
./build.sh kernel    # amd64 oder arm64
./build.sh image     # nur arm64 (Tuxphone baut nativ)
```

Braucht Docker und etwa 40 GB freien Speicherplatz.

## Flashen

Der Bootloader muss entsperrt sein. Alle Dateien eines Builds in einen Ordner legen.

```bash
./flash.sh --detect-panel          # optional, solange Android mit adb läuft
# Telefon aus, Lautstärke runter + Power halten, USB anschließen
./flash.sh --panel tianma --try    # erster Test: boot-Partition bleibt unberührt
./flash.sh --panel tianma --boot-only   # es läuft: Boot-Image fest schreiben
```

Auch `--try` löscht `dtbo` und `userdata`. Schwarzer Bildschirm: vermutlich das andere Panel,
`./flash.sh --panel huaxing --boot-only`.

### Wenn es nicht startet

`./flash.sh --panel <Panel> --boot-only --debug` zeigt alle Startmeldungen auf dem Display.
Die letzten Zeilen fotografieren oder filmen.

### Zurück zu Android

Die MIUI-Fastboot-ROM für vayu mit `flash_all.sh` flashen, das stellt `boot`, `dtbo` und `userdata` wieder her.
Nicht `flash_all_lock.sh` verwenden.

## Stand

Ohne Telefon getestet:

- Patches und mkosi-Konfiguration: Tuxphones `prepare.sh` läuft durch, mkosi akzeptiert das Ergebnis
- Bootkette in QEMU (x86, systemd 255): 4K-Datenträger → `userdata` → Loop → verity → Erstpartitionierung →
  `/` und `/home`, zweiter Start, manipuliertes `/usr` wird abgelehnt
- Boot-Image: byteidentisch mit `mkbootimg`
- allgemeine Kernel-Optionen gegen Linux 7.0

Nicht getestet: der vollständige Image-Build und alles auf dem Telefon. Bekannte Grenzen des Mainline-Kernels
auf vayu: Modem (Telefonie, SMS, Daten) unzuverlässig, keine Kameras. Audio, Bluetooth, Sensoren und Standby: offen.
Der Ladetreiber stoppt bei 4,02 V (etwa 72 %).

## Aufbau

| Pfad | Inhalt |
|---|---|
| `versions.env` | feste Versionen und Prüfsummen |
| `kernel/` | Konfiguration, Fragment, Patches |
| `tuxphone/0001-add-sm8150-vayu.patch` | Änderungen an Tuxphones Skripten |
| `tuxphone/devices/sm8150/` | Geräteprofil, initrd-Dienst, `make-boot.py` |

## Dank

[Tuxphone](https://github.com/LiohMoeller/Tuxphone) (Lioh Möller),
[BengalOS](https://salsa.debian.org/BengalOS-team/bengalos-recipes),
vayu-Portierung von postmarketOS/Nura (Arseniy Velikanov, Ali Nasrullayev): Kernel-Konfiguration, Patches, Firmware, Audioprofil,
[noobed-max/vayu-debian-mainline-linux](https://github.com/noobed-max/vayu-debian-mainline-linux) (GPL-2.0): Patches 0100, 0202, 0203 und Device-Tree-Korrekturen.
Die Firmware ist proprietär und wird erst beim Bauen heruntergeladen.
