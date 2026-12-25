#!/usr/bin/env python3
"""Make the initrd small enough for ABL on vayu.

The first reserved region starts at 0x85700000, so there are 87 MiB for the
unpacked kernel (36 MiB), the initrd and the device tree. Tuxphone's initrd
(70 MiB) does not fit.

Drops documentation, wallpapers, perl, image loaders and then every shared
library that nothing left in the archive uses.
"""
from fnmatch import fnmatch
import json
import re
import struct
import subprocess

DROP = """
usr/share/doc/* usr/share/man/* usr/share/info/* usr/share/locale/* usr/share/bug/* usr/share/lintian/*
usr/share/mime/* usr/share/X11/* usr/share/xkeyboard-config-2/* usr/share/icons/*
usr/share/desktop-base/*/grub/* usr/share/desktop-base/*/wallpaper/* usr/share/desktop-base/*/lockscreen/*
usr/share/desktop-base/*/login/* usr/share/desktop-base/*/gnome/*
usr/share/perl/* usr/share/perl5/* usr/lib/aarch64-linux-gnu/perl/* usr/lib/aarch64-linux-gnu/perl5/*
usr/lib/aarch64-linux-gnu/perl-base/* usr/bin/perl*
usr/libexec/glycin-loaders/* usr/share/glycin-loaders/* usr/bin/glycin*
usr/lib/aarch64-linux-gnu/gdk-pixbuf-2.0/* usr/lib/aarch64-linux-gnu/gio/*
usr/lib/aarch64-linux-gnu/gconv/*
usr/lib/aarch64-linux-gnu/plymouth/label-pango.so
usr/lib/klibc/* usr/lib/klibc-*.so usr/share/initramfs-tools/*
usr/bin/btrfs* usr/bin/mkfs.btrfs usr/sbin/btrfs* usr/sbin/mkfs.btrfs usr/sbin/fsck.btrfs
usr/bin/networkctl usr/bin/systemd-nspawn usr/bin/systemd-vmspawn usr/bin/machinectl usr/bin/portablectl
usr/bin/importctl usr/bin/systemd-analyze usr/bin/bwrap usr/bin/update-mime-database
""".split()
LOW_MEMORY = 87  # MiB, 0x80000000 - 0x85700000
DT_RESERVE = 5   # MiB, device tree and alignment
LIBDIR = "usr/lib/aarch64-linux-gnu/"
KEEP_LIBS = ("libnss_*", "libgcc_s.so*", "libtss2-tcti-device.so*", "ld-linux*")


def read_cpio(data):
    """Return [(header fields, name, content)] of concatenated newc archives."""
    pos, out = 0, []
    while True:
        while pos < len(data) and data[pos] == 0:
            pos += 1
        if pos >= len(data):
            return out
        if data[pos:pos + 6] not in (b"070701", b"070702"):
            raise SystemExit(f"initrd: unexpected data at offset {pos}")
        head = [int(data[pos + 6 + 8 * i:pos + 14 + 8 * i], 16) for i in range(13)]
        name = data[pos + 110:pos + 109 + head[11]].decode()
        start = (pos + 110 + head[11] + 3) & ~3
        pos = (start + head[6] + 3) & ~3
        if name != "TRAILER!!!":
            out.append((head, name, data[start:start + head[6]]))


def write_cpio(entries):
    out = bytearray()
    trailer = ([0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, 0, 0], "TRAILER!!!", b"")
    for ino, (head, name, content) in enumerate(entries + [trailer], 1):
        raw = name.encode() + b"\0"
        head = list(head)
        head[0], head[6], head[11], head[12] = ino, len(content), len(raw), 0
        if head[4] > 1 and head[1] & 0o170000 == 0o100000:
            raise SystemExit(f"initrd: hard link {name} is not supported")
        out += b"070701" + b"".join(b"%08X" % v for v in head) + raw
        out += bytes(-len(out) % 4) + content
        out += bytes(-len(out) % 4)
    return bytes(out)


def elf_libs(blob):
    """Sonames an ELF64-LE file needs, plus systemd's dlopen() notes."""
    if blob[:6] != b"\x7fELF\x02\x01":
        return set()
    phoff, phsize, phnum = struct.unpack_from("<Q", blob, 32)[0], *struct.unpack_from("<HH", blob, 54)
    loads, dyn = [], None
    for i in range(phnum):
        kind, _, off, vaddr, _, fsize = struct.unpack_from("<IIQQQQ", blob, phoff + i * phsize)
        if kind == 1:
            loads.append((vaddr, off, fsize))
        elif kind == 2:
            dyn = (off, fsize)
    libs = set()
    if dyn:
        tags = [struct.unpack_from("<QQ", blob, p) for p in range(dyn[0], sum(dyn), 16)]
        strtab = next((v for t, v in tags if t == 5), None)
        if strtab is not None:
            base = next(off + strtab - va for va, off, size in loads if va <= strtab < va + size)
            for tag, value in tags:
                if tag == 0:
                    break
                if tag == 1:
                    libs.add(blob[base + value:blob.index(b"\0", base + value)].decode())
    for note in re.findall(rb'\[\{"feature":.*?\}\]', blob, re.S):
        try:
            for item in json.loads(note):
                libs.update(item["soname"])
        except (ValueError, KeyError):
            pass
    return libs


def zstd(args, data):
    return subprocess.run(["zstd", "-q", *args], input=data, stdout=subprocess.PIPE, check=True).stdout


def unpack(initrd):
    """Members may be zstd frames or plain cpio (mkosi appends the modules)."""
    out, pos = b"", 0
    while pos < len(initrd):
        if initrd[pos] == 0:
            pos += 1
        elif initrd[pos:pos + 4] == b"\x28\xb5\x2f\xfd":
            end = frame_end(initrd, pos)
            out += zstd(["-dc"], initrd[pos:end])
            pos = end
        else:
            return out + initrd[pos:]
    return out


def frame_end(data, pos):
    flags = data[pos + 4]
    single, checksum = flags >> 5 & 1, flags >> 2 & 1
    pos += 5 + (not single) + (0, 1, 2, 4)[flags & 3] + (1 if single and not flags >> 6 else (0, 2, 4, 8)[flags >> 6])
    while True:
        block = int.from_bytes(data[pos:pos + 3], "little")
        pos += 3 + (1 if block >> 1 & 3 == 1 else block >> 3)
        if block & 1:
            return pos + 4 * checksum


def shrink(initrd):
    before = read_cpio(unpack(initrd))
    entries = [e for e in before if not any(fnmatch(e[1], p) for p in DROP)]
    lib = lambda name: name.startswith(LIBDIR) and "/" not in name[len(LIBDIR):] and ".so" in name
    libs = {name[len(LIBDIR):]: (head, content) for head, name, content in entries if lib(name)}
    todo = [so for head, name, content in entries if not lib(name) for so in elf_libs(content)]
    todo += [so for so in libs if any(fnmatch(so, p) for p in KEEP_LIBS)]
    used, missing = set(), set()
    while todo:
        so = todo.pop()
        if so in used:
            continue
        if so not in libs:
            missing.add(so)
            continue
        used.add(so)
        head, content = libs[so]
        if head[1] & 0o170000 == 0o120000:
            todo.append(content.decode().rsplit("/", 1)[-1])
        else:
            todo += elf_libs(content)
    entries = [e for e in entries if not lib(e[1]) or e[1][len(LIBDIR):] in used]
    # Optional dlopen() libraries were never there; anything else is our fault.
    lost = missing & {name[len(LIBDIR):] for _, name, _ in before if lib(name)}
    if lost:
        raise SystemExit(f"initrd: libraries lost: {sorted(lost)}")
    return zstd(["-19", "-T0", "-c"], write_cpio(entries))


def check_memory(image, initrd):
    """ABL puts kernel, initrd and device tree into the first LOW_MEMORY MiB."""
    kernel = struct.unpack_from("<Q", image, 16)[0]
    need = (kernel + len(initrd)) / 2**20 + DT_RESERVE
    if need > LOW_MEMORY:
        raise SystemExit(f"Kernel and initrd need {need:.0f} MiB, only {LOW_MEMORY} MiB are available")
