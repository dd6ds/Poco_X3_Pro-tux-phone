# Tuxphone für das Xiaomi POCO X3 Pro (vayu)

🇬🇧 [English version](README.md)

Inoffizielle Portierung von [Tuxphone](https://github.com/LiohMoeller/Tuxphone) (unveränderliches
Debian Sid mit KDE Plasma Mobile) auf das **Xiaomi POCO X3 Pro** (`vayu` / `bhima`, Snapdragon 860 / SM8150).

> ⚠️ **Experimentell, bisher auf einem einzigen Telefon getestet.** Siehe [Stand](#stand).
> **Das Flashen löscht alle Daten auf dem Telefon.** Für den Rückweg die MIUI-Fastboot-ROM bereithalten.

## Unterschiede zu den offiziellen Geräten

| | Tuxphone (OnePlus 6, Pixel 3a) | Diese Portierung |
|---|---|---|
| Start | U-Boot → systemd-boot → UKI | genauso, U-Boot für dieses Gerät wird mitgebaut |
| Kernel | BengalOS-Pakete | `v7.0.0-sm8150` (postmarketOS/Nura) + Patches |
| Firmware | wird aus den Android-Partitionen geholt | `firmware-xiaomi-vayu`, im Image enthalten |
| `/usr` | EROFS + dm-verity, Signatur geprüft | genauso |
| Updates | signiertes OTA, A/B, Rollback | genauso, eigener Kanal und eigener Schlüssel (siehe [Updates](#updates)) |

Der Original-Bootloader startet U-Boot aus der `boot`-Partition. U-Boot findet das Systemabbild in `userdata`
und startet dort systemd-boot. Der Kernel (UKI) enthält die Device-Trees beider Displays und nimmt den, mit dem
U-Boot läuft. Deshalb hängt nur das U-Boot-Image vom Panel ab.
Das Startmenü erscheint für 5 Sekunden. Lautstärke runter beim Start öffnet das Menü von U-Boot.

## Bauen mit GitHub Actions

1. Diesen Ordner in ein **öffentliches** GitHub-Repository pushen (kostenlose arm64-Runner).
2. **Actions → "Build Tuxphone (POCO X3 Pro / vayu)" → Run workflow**.
3. Ergebnis: Vorabversion `vayu-<Nummer>` und das Artefakt `tuxphone-vayu` (5 Tage).

Der Kernel wird zwischengespeichert und nur neu gebaut, wenn sich `kernel/`, `scripts/` oder `versions.env` ändern.

## Lokal bauen

```bash
./build.sh kernel    # amd64 oder arm64
./build.sh uboot     # amd64 oder arm64, nach dem Kernel
./build.sh image     # nur arm64 (Tuxphone baut nativ)
```

Braucht Docker und etwa 40 GB freien Speicherplatz.

## Updates

Es gibt zwei Bereiche für das System. Ein Update kommt in den freien, die Daten bleiben. Startet die neue Version
dreimal nicht, nimmt das Telefon wieder die alte. Es prüft jedes Update mit dem Schlüssel `ota/public.gpg` aus
dem Image. Der private Schlüssel liegt **nur auf dem eigenen Rechner**, GitHub kann nichts unterschreiben.

```bash
ota/setup-key.sh     # einmal: Schlüssel anlegen, Sicherung auf einen USB-Stick kopieren
git add ota/public.gpg && git commit -m "Key for updates" && git push
```

Danach bauen. Builds ohne `ota/public.gpg` suchen keine Updates. Einen getesteten Build freigeben:

```bash
ota/sign.sh 9        # Build vayu-9 unterschreiben
git push             # der Workflow "Publish update" veröffentlicht ihn
```

Auf dem Telefon in der App „Tuxphone Update" installieren oder im Terminal mit `updatectl update`, dann neu starten.
Ohne den privaten Schlüssel sind keine Updates mehr möglich, nur noch neu flashen. In einem Fork zuerst `OTA_REPO` in
`ota/config.sh` ändern.

## Flashen

Der Bootloader muss entsperrt sein. Alle Dateien eines Builds in einen Ordner legen.

```bash
./flash.sh --detect-panel          # optional, solange Android mit adb läuft
# Telefon aus, Lautstärke runter + Power halten, USB anschließen
./flash.sh --panel tianma --try    # erster Test: boot-Partition bleibt unberührt
./flash.sh --panel tianma --boot-only   # es läuft: U-Boot fest schreiben
```

Auch `--try` löscht `dtbo` und `userdata`. Schwarzer Bildschirm: vermutlich das andere Panel,
`./flash.sh --panel huaxing --boot-only`.

### Wenn es nicht startet

Im Startmenü „Verbose Boot“ wählen (Lautstärketasten, Bestätigen mit Power), dann erscheinen alle Startmeldungen.
Die letzten Zeilen fotografieren oder filmen.

### Zurück zu Android

Die MIUI-Fastboot-ROM für vayu mit `flash_all.sh` flashen, das stellt `boot`, `dtbo` und `userdata` wieder her.
Nicht `flash_all_lock.sh` verwenden.

## Stand

Getestet auf einem Telefon (Tianma-Panel) am 25. Dezember 2026:

| Geht | Teilweise | Geht nicht |
|---|---|---|
| Start, Display, Touch, SD-Karte | Mikrofon: unteres Mikrofon, nur linker Kanal | Front-, Makro- und Tiefenkamera |
| WLAN | | |
| Lautsprecher, Klinkenbuchse | Videos im Browser: zeichnet der Prozessor, braucht mehr Akku | |
| Taschenlampe, Bluetooth-Audio | Haupt- und Ultraweitwinkel-Kamera: Fotos und Video, Farben nicht abgestimmt | |
| Sperrbildschirm | Anrufe: keine Echo-Unterdrückung, keine Lautstärketasten, nicht über Bluetooth, Bildschirm bleibt am Ohr an | |
| SMS, mobile Daten (LTE), Anrufe | | |

Oberfläche und Sperrbildschirm froren anfangs durch GPU-Hänger ein. `FD_MESA_DEBUG=sysmem` verhindert das.
Für Videos im Browser reicht das nicht, deshalb läuft Qt WebEngine mit `--disable-gpu`.

> ⚠️ **Für Notrufe nicht auf dieses Telefon verlassen.** Sie sind nicht getestet.

Nicht getestet: Notrufe, Sensoren, Standby, Huaxing-Panel, zweite SIM.
Geladen wird bis 4,30 V, bei Xiaomi bis 4,45 V. Die Temperaturgrenzen der Hardware sind aktiv. Die WLAN-Adresse kann sich nach einem Neustart ändern.

### Mobile Daten

Die SIM-PIN am Telefon eingeben, dann die Verbindung einmal anlegen, mit dem APN deines Anbieters:

```bash
sudo nmcli con add type gsm ifname '*' con-name mobil apn internet \
    gsm.home-only yes gsm.pin-flags 4 gsm.password-flags 4
```

`home-only` schaltet sie beim Roaming ab. Ohne die beiden Flags verdeckt ein zweites PIN-Fenster das erste.

### Gelöste Modemprobleme

- Das Netzwerk blieb stehen, sobald die Datenschnittstelle startete: Im Treiber für IPA v4.1 waren
  Kanal und Endpunkt vertauscht (Patch 0302).
- Modemabsturz `rflm_qlnk_ls_retry_cnt < 2` nach einigen Sekunden: `fw_devlink.sync_state=timeout` auf
  der Kernel-Kommandozeile. [MyeOS](https://github.com/privacyportalUK/myeos-gm1920) beschreibt beides.
- „QMI protocol error" beim Entsperren der SIM: ModemManager schickt die PIN an Platz 1, das erste
  Fach ist aber Platz 2. Korrigierter Dienst in `modemmanager/`.
- Anrufe ohne Ton: q6voice-Treiber (Patches 0399 bis 0419) und der Dienst `vayu-call-audio`.

### Kameras

| Kamera | Sensor | Patches |
|---|---|---|
| Hauptkamera, 12 MP (48 MP zusammengefasst) | IMX582 | 0503 bis 0505, Treiber von Luca Weiss für das Fairphone 4 |
| Ultraweitwinkel, 8 MP | OV8856 | 0500 bis 0502 |

Das Bild berechnet libcamera auf der GPU, ohne Xiaomis Bildverarbeitung. Einen Autofokus
hat es auch nicht, deshalb bewegt die Kamera-App das Objektiv der Hauptkamera selbst: wenn sich das Motiv
ändert und dort, wo man tippt. Die Ultraweitwinkel-Kamera hat einen festen Fokus.
Videos kodiert die CPU. Debians Kamera-App nimmt zu langsam, auf der Seite liegend und verzerrt auf, deshalb
enthält das Image eine korrigierte (`plasma-camera/`), solange Debian dieselbe Version hat. Voreingestellt
sind 720p.

### Gelöste Startprobleme

- „Booting OKAY", danach wieder Fastboot: ABL kann Androids `dtbo` nicht anwenden. `flash.sh` löscht es.
- U-Boot blieb ohne Meldung stehen: Es sucht Spannungsregler nach Namen, beide PMICs hatten ein `ldo1` (Patch 0601).
- Der Kernel fand sein initrd nicht: ABL meldet die leere Ramdisk des U-Boot-Images weiter (`uboot/`).

## Aufbau

| Pfad | Inhalt |
|---|---|
| `versions.env` | feste Versionen und Prüfsummen |
| `kernel/` | Konfiguration, Fragment, Patches |
| `modemmanager/` | Patch für den SIM-Steckplatz |
| `plasma-camera/` | Patches für Videoaufnahmen und Autofokus |
| `uboot/` | Patch für U-Boot, Verpackung als Android-Boot-Image |
| `ota/` | Schlüssel anlegen, Updates unterschreiben und veröffentlichen |
| `tuxphone/0001-add-sm8150-vayu.patch` | Änderungen an Tuxphones Skripten |
| `tuxphone/devices/sm8150/` | Geräteprofil, Gesprächston |

## Dank

[Tuxphone](https://github.com/LiohMoeller/Tuxphone) (Lioh Möller),
[BengalOS](https://salsa.debian.org/BengalOS-team/bengalos-recipes),
postmarketOS „tauchgang“: U-Boot für Qualcomm-Telefone,
vayu-Portierung von postmarketOS/Nura (Arseniy Velikanov, Ali Nasrullayev): Kernel-Konfiguration, Patches, Firmware, Audioprofil,
[noobed-max/vayu-debian-mainline-linux](https://github.com/noobed-max/vayu-debian-mainline-linux) (GPL-2.0): Patches 0100, 0202, 0203 und Device-Tree-Korrekturen,
[Macieqowski/Linux-duo](https://github.com/Macieqowski/Linux-duo) (GPL-2.0): q6voice-Serie für SM8150, auf Basis des
Treibers von Stephan Gerhold und anderen, und der Kamera-Teil für SM8150,
[sm6350-mainline](https://github.com/sm6350-mainline/linux) (GPL-2.0, Luca Weiss): IMX582-Treiber,
[MyeOS](https://github.com/privacyportalUK/myeos-gm1920): Analyse des Modemabsturzes.
Die Firmware ist proprietär und wird erst beim Bauen heruntergeladen.

## Lizenz

GPL-2.0, siehe [LICENSE](LICENSE), sofern in einer Datei nichts anderes steht. Die Patches für Kernel, ModemManager,
plasma-camera und Tuxphones Skripte ändern fremde Arbeit: Dort gelten die Bedingungen des jeweiligen Projekts.
