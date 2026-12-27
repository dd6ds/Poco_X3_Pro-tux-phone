#!/usr/bin/env python3
"""Pack U-Boot and a device tree into an Android boot image for vayu.

    make-image.py u-boot-nodtb.bin DEVICE.dtb OUT.img

Header v0 with an appended device tree, that is what the stock bootloader (ABL)
starts from the boot partition. Offsets from the postmarketOS port.
"""
import gzip
import hashlib
from pathlib import Path
import struct
import sys

PAGE = 4096
KERNEL_ADDR, RAMDISK_ADDR, TAGS_ADDR = 0x8000, 0x1000000, 0x100


def boot_image(kernel, ramdisk):
    sha = hashlib.sha1()
    for blob in (kernel, ramdisk, b""):
        sha.update(blob + struct.pack("<I", len(blob)))
    header = struct.pack(
        "<8s10I16s512s32s1024s", b"ANDROID!",
        len(kernel), KERNEL_ADDR, len(ramdisk), RAMDISK_ADDR, 0, 0, TAGS_ADDR,
        PAGE, 0, 0, b"", b"", sha.digest(), b"")
    return b"".join(blob + bytes(-len(blob) % PAGE) for blob in (header, kernel, ramdisk))


def main():
    if len(sys.argv) != 4:
        raise SystemExit(__doc__)
    uboot, dtb = Path(sys.argv[1]).read_bytes(), Path(sys.argv[2]).read_bytes()
    if uboot[0x38:0x3C] != b"ARM\x64":
        raise SystemExit(f"{sys.argv[1]}: no arm64 image header")
    if dtb[:4] != b"\xd0\x0d\xfe\xed":
        raise SystemExit(f"{sys.argv[2]}: not a device tree")
    # Dummy ramdisk, like the image that was tested. See the env patch.
    image = boot_image(gzip.compress(uboot, 9, mtime=0) + dtb, gzip.compress(b"\0", mtime=0))
    Path(sys.argv[3]).write_bytes(image)
    print(f"{sys.argv[3]}: {len(image)} bytes")


if __name__ == "__main__":
    main()
