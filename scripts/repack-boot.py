#!/usr/bin/env python3
"""Repack a boot image of an existing build with a small initrd.

    repack-boot.py [--keep-dtbo] [--dtb NEW.dtb] [--append ARGS] BOOT.img OUT.img

--keep-dtbo: only for "fastboot boot", to test while Android is still installed.
ABL applies Android's dtbo overlay to our device tree. The labels it refers to
do not exist there, so ABL gives up ("Booting OKAY", stays in fastboot). Empty
target nodes for all labels let the overlay apply without effect. Label list and
idea: noobed-max/vayu-debian-mainline-linux.
"""
import argparse
import hashlib
from pathlib import Path
import struct
import sys
import zlib

DEVICE = Path(__file__).resolve().parent.parent / "tuxphone/devices/sm8150"
sys.dont_write_bytecode = True
sys.path.insert(0, str(DEVICE))
from shrink_initrd import check_memory, shrink  # noqa: E402

BEGIN, END, PROP, NOP = 1, 2, 3, 4


def pad4(b):
    return b + bytes(-len(b) % 4)


def add_sinks(dtb, labels):
    magic, total, o_struct, o_str, o_rsv, ver, compat, cpu, s_str, s_struct = struct.unpack_from(">10I", dtb)
    if magic != 0xD00DFEED or ver < 17 or total > len(dtb):
        raise SystemExit("No usable device tree")
    tree, strings = dtb[o_struct:o_struct + s_struct], dtb[o_str:o_str + s_str]
    name = lambda off: strings[off:strings.index(b"\0", off)]
    pos, depth, top, root_end = 0, 0, 0, None
    while root_end is None:
        tok = struct.unpack_from(">I", tree, pos)[0]
        if tok == BEGIN:
            end = tree.index(b"\0", pos + 4)
            if tree[pos + 4:end] in (b"__symbols__", b"vayu-dtbo-sink"):
                raise SystemExit("Device tree already has symbols")
            depth, pos = depth + 1, (end + 4) // 4 * 4
        elif tok == PROP:
            size, off = struct.unpack_from(">II", tree, pos + 4)
            if name(off) == b"phandle":
                top = max(top, struct.unpack_from(">I", tree, pos + 12)[0])
            pos += 12 + (size + 3) // 4 * 4
        elif tok == END:
            depth -= 1
            if depth == 0:
                root_end = pos
            pos += 4
        elif tok == NOP:
            pos += 4
        else:
            raise SystemExit("Damaged device tree")

    def string(s):
        nonlocal strings
        off = len(strings)
        strings += s.encode() + b"\0"
        return off

    begin = lambda n: struct.pack(">I", BEGIN) + pad4(n.encode() + b"\0")
    prop = lambda off, v: struct.pack(">III", PROP, len(v), off) + pad4(v)
    end = struct.pack(">I", END)
    phandle = string("phandle")
    sinks, symbols = begin("vayu-dtbo-sink"), begin("__symbols__")
    for i, label in enumerate(labels, 1):
        sinks += begin(f"sink-{label}") + prop(phandle, struct.pack(">I", top + i)) + end
        symbols += prop(string(label), f"/vayu-dtbo-sink/sink-{label}".encode() + b"\0")
    tree = tree[:root_end] + sinks + end + symbols + end + tree[root_end:]
    rsv = dtb[o_rsv:min(o for o in (o_struct, o_str) if o > o_rsv)]
    o_rsv, o_struct = 40, 40 + len(rsv)
    o_str = o_struct + len(tree)
    header = struct.pack(">10I", magic, o_str + len(strings), o_struct, o_str, o_rsv,
                         17, 16, cpu, len(strings), len(tree))
    return header + rsv + tree + strings


def main():
    p = argparse.ArgumentParser()
    p.add_argument("--keep-dtbo", action="store_true")
    p.add_argument("--dtb", type=Path, help="use this device tree instead")
    p.add_argument("--append", help="add this to the kernel command line")
    p.add_argument("input", type=Path)
    p.add_argument("output", type=Path)
    a = p.parse_args()
    data = a.input.read_bytes()
    if data[:8] != b"ANDROID!":
        raise SystemExit("Not an Android boot image")
    ksize, rsize, page = (struct.unpack_from("<I", data, o)[0] for o in (8, 16, 36))
    up = lambda n: (n + page - 1) // page * page
    kernel, ramdisk = data[page:page + ksize], data[page + up(ksize):][:rsize]
    z = zlib.decompressobj(31)
    image = z.decompress(kernel)
    dtb = z.unused_data
    kernel = kernel[:-len(dtb)]
    if a.dtb:
        dtb = a.dtb.read_bytes()
    if a.keep_dtbo:
        dtb = add_sinks(dtb, (DEVICE / "dtbo-labels.txt").read_text().split())
    kernel += dtb
    ramdisk = shrink(ramdisk)
    check_memory(image, ramdisk)
    sha = hashlib.sha1()
    for blob in (kernel, ramdisk, b""):
        sha.update(blob + struct.pack("<I", len(blob)))
    header = bytearray(data[:page])
    struct.pack_into("<I", header, 8, len(kernel))
    struct.pack_into("<I", header, 16, len(ramdisk))
    if a.append:
        line = bytes(header[64:576]).split(b"\0")[0] + b" " + a.append.encode()
        if len(line) > 511:
            raise SystemExit(f"Kernel command line too long: {len(line)} > 511")
        header[64:576] = line.ljust(512, b"\0")
    header[576:608] = sha.digest().ljust(32, b"\0")
    out = b"".join(b + bytes(-len(b) % page) for b in (bytes(header), kernel, ramdisk))
    a.output.write_bytes(out)
    print(f"{a.output}: {len(out) / 2**20:.1f} MiB (initrd {len(ramdisk) / 2**20:.1f} MiB)")


if __name__ == "__main__":
    main()
