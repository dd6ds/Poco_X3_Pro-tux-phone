#!/usr/bin/env python3
"""Build Android boot images for vayu from a finished Tuxphone build.

Kernel and initrd come out of the UKI, the root hash of /usr out of the GPT.
Boot image and userdata image therefore always belong together.
"""
import argparse
import gzip
import hashlib
from pathlib import Path
import struct
import uuid
import zlib

from shrink_initrd import check_memory, shrink

# Bootloader offsets from the postmarketOS port (header v0, appended DTB)
PAGE = 4096
KERNEL_ADDR, RAMDISK_ADDR, TAGS_ADDR = 0x8000, 0x1000000, 0x100
BOOT_PARTITION = 128 * 1024 * 1024

USR_ARM64 = uuid.UUID("b0e01050-ee5f-4390-949a-9101b17104e9")
USR_VERITY_ARM64 = uuid.UUID("6e11a4e7-fbca-4ded-b9e9-e1a512bb664e")


def uki_sections(path):
    data = path.read_bytes()
    pe = struct.unpack_from("<I", data, 0x3C)[0]
    if data[:2] != b"MZ" or data[pe:pe + 4] != b"PE\0\0":
        raise SystemExit(f"{path}: not a PE file")
    count = struct.unpack_from("<H", data, pe + 6)[0]
    opt = struct.unpack_from("<H", data, pe + 20)[0]
    sections = {}
    for i in range(count):
        off = pe + 24 + opt + 40 * i
        name = data[off:off + 8].rstrip(b"\0").decode()
        vsize, _, rsize, rptr = struct.unpack_from("<IIII", data, off + 8)
        # Extra UKI profiles come later and may repeat sections; keep the first.
        sections.setdefault(name, data[rptr:rptr + min(vsize, rsize)])
    return sections


def usr_hash(raw, usr=USR_ARM64, verity=USR_VERITY_ARM64):
    """systemd-repart puts the root hash into the two partition UUIDs."""
    with raw.open("rb") as f:
        f.seek(4096)
        header = f.read(512)
        if header[:8] != b"EFI PART":
            raise SystemExit(f"{raw}: no GPT with 4096-byte sectors")
        lba, count, size, crc = struct.unpack_from("<QIII", header, 72)
        f.seek(lba * 4096)
        table = f.read(count * size)
    if zlib.crc32(table) != crc:
        raise SystemExit(f"{raw}: damaged GPT")
    found = {}
    for i in range(0, len(table), size):
        kind = uuid.UUID(bytes_le=table[i:i + 16])
        if kind in (usr, verity):
            if kind in found:
                raise SystemExit(f"{raw}: more than one partition of type {kind}")
            found[kind] = uuid.UUID(bytes_le=table[i + 16:i + 32]).hex
    if len(found) != 2:
        raise SystemExit(f"{raw}: /usr or its verity partition is missing")
    return found[usr] + found[verity]


def cmdline(roothash, debug=False):
    args = [
        "root=PARTLABEL=Tuxphone-root", "rw",
        # The camera clock controller has no driver here, so rpmhpd would keep
        # its boot-time votes for all power domains forever. The modem then
        # crashes on its first wake-up (rflm_qlnk_ls_retry_cnt < 2).
        "fw_devlink.sync_state=timeout",
        "mount.usr=/dev/mapper/usr", "mount.usrflags=ro",
        f"usrhash={roothash}",
        "systemd.mount-extra=PARTLABEL=Tuxphone-home:/home",
        # Everything is named explicitly, there is no EFI to discover it from.
        "systemd.gpt_auto=no",
        "systemd.firstboot=off", "audit=0", "panic=10", "console=tty0",
    ]
    if debug:
        args += ["loglevel=7", "plymouth.enable=0",
                 "systemd.journald.forward_to_console=1"]
    else:
        args += ["quiet", "splash"]
    return " ".join(args)


def boot_image(kernel, ramdisk, line):
    line = line.encode()
    # Stay within the first field: not every ABL passes on extra_cmdline.
    if len(line) > 511:
        raise SystemExit(f"Kernel command line too long: {len(line)} > 511")
    sha = hashlib.sha1()
    for blob in (kernel, ramdisk, b""):
        sha.update(blob)
        sha.update(struct.pack("<I", len(blob)))
    header = struct.pack(
        "<8s10I16s512s32s1024s", b"ANDROID!",
        len(kernel), KERNEL_ADDR, len(ramdisk), RAMDISK_ADDR, 0, 0, TAGS_ADDR,
        PAGE, 0, 0, b"", line, sha.digest(), b"")
    return b"".join(blob + bytes(-len(blob) % PAGE) for blob in (header, kernel, ramdisk))


def main():
    p = argparse.ArgumentParser()
    p.add_argument("--uki", type=Path, required=True)
    p.add_argument("--raw", type=Path, required=True)
    p.add_argument("--dtb-dir", type=Path, required=True)
    p.add_argument("--out", type=Path, required=True)
    a = p.parse_args()
    sections = uki_sections(a.uki)
    image, initrd = sections[".linux"], sections[".initrd"]
    if image[0x38:0x3C] != b"ARM\x64":
        raise SystemExit("Kernel in the UKI is not an uncompressed arm64 Image")
    initrd = shrink(initrd)
    check_memory(image, initrd)
    packed = gzip.compress(image, 9, mtime=0)
    roothash = usr_hash(a.raw)
    for panel in ("huaxing", "tianma"):
        dtb = (a.dtb_dir / f"{panel}.dtb").read_bytes()
        for debug in (False, True):
            data = boot_image(packed + dtb, initrd, cmdline(roothash, debug))
            name = f"boot-vayu-{panel}{'-debug' if debug else ''}.img"
            if len(data) > BOOT_PARTITION:
                raise SystemExit(f"{name}: {len(data)} bytes do not fit into the boot partition")
            (a.out / name).write_bytes(data)
            print(f"{name}: {len(data) / 2**20:.1f} MiB (initrd {len(initrd) / 2**20:.1f} MiB)")
    print("usrhash", roothash)


if __name__ == "__main__":
    main()
