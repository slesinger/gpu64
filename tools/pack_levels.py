#!/usr/bin/env python3
# Copyright (c) 2026 Honza Slesinger. GPL-3.0-or-later (see LICENSE).
"""pack_levels.py: every .g64lev in one REU image, the level pack.

    tools/pack_levels.py OUT.reu E1M1=build/e1m1.g64lev E1M2=build/e1m2.g64lev
    tools/pack_levels.py --list OUT.reu
    tools/pack_levels.py --stamp FILE.reu      # (re)stamp a finished image

Ship OUT.reu next to the game under the same name; the game PRG loads it
with gpuLoadPack (sdk/gpu64_pack.inc). The firmware takes LOAD_LEVEL slot N from
the pack's Nth level, in argument order, straight out of REU memory. The
pack is the only place the firmware takes levels and pictures from: a game
ships as its PRG plus this image.

Format (little-endian, gpu64_level.h GPU64_PACK_*):
  0 'G64P'  4 u16 version 1  6 u16 count  8 u32 image bytes
  12 u32 FNV-1a of the directory
  16 count x {u32 offset, u32 bytes, u32 FNV-1a of the level, char name[4]}
Levels start 4 KB aligned. The image is padded to 128 KB, RAD's smallest REU.

The stamp, 32 bytes at $0F00 (free: the directory ends by $90):
  0 'G64N'  4 char name[12], the file's 8.3 name in capitals, zero padded
  16 u32 file bytes  20 u32 FNV-1a of the whole file with these 32 bytes zero
  24..31 zero
On a C64 Ultimate the player loads the .reu into the C64U's own REU; the game
finds it there by this stamp (name = the name it asks for) and gpu64 caches
it under (bytes, FNV). Stamp last, after every other byte is final.
"""
import struct
import sys

MAGIC = b'G64P'
VERSION = 1
MAX_SLOTS = 8
ALIGN = 4096
MIN_IMAGE = 128 * 1024


def fnv(b):
    h = 2166136261
    for x in b:
        h = ((h ^ x) * 16777619) & 0xffffffff
    return h


def pack(levels):
    """levels: [(name, bytes)] -> image bytes."""
    if not 0 < len(levels) <= MAX_SLOTS:
        raise ValueError('1..%d levels' % MAX_SLOTS)
    ofs = ALIGN
    dirb = b''
    body = bytearray(ALIGN)
    for name, data in levels:
        dirb += struct.pack('<III4s', ofs, len(data), fnv(data),
                            name.encode('ascii')[:4].ljust(4, b'\0'))
        body += data
        ofs += len(data)
        pad = -ofs % ALIGN
        body += bytes(pad)
        ofs += pad
    if len(body) < MIN_IMAGE:
        body += bytes(MIN_IMAGE - len(body))
    hdr = MAGIC + struct.pack('<HHII', VERSION, len(levels), len(body), fnv(dirb))
    body[0:len(hdr) + len(dirb)] = hdr + dirb
    return bytes(body)


STAMP_AT = 0x0F00
STAMP_LEN = 32
STAMP_MAGIC = b'G64N'


def stamp(img, name):
    """img (bytearray), the file name it ships under -> stamped in place."""
    n = name.upper().encode('ascii')
    base, _, ext = name.upper().partition('.')
    if not (0 < len(base) <= 8 and len(ext) <= 3) or len(n) > 12:
        raise ValueError('%s: not an 8.3 name' % name)
    if len(img) < STAMP_AT + STAMP_LEN:
        raise ValueError('image too small for a stamp')
    old = bytes(img[STAMP_AT:STAMP_AT + STAMP_LEN])
    if any(old) and old[:4] != STAMP_MAGIC:
        raise ValueError('bytes $%04x-$%04x are in use' % (STAMP_AT, STAMP_AT + STAMP_LEN - 1))
    img[STAMP_AT:STAMP_AT + STAMP_LEN] = bytes(STAMP_LEN)
    h = fnv(img)
    img[STAMP_AT:STAMP_AT + STAMP_LEN] = (STAMP_MAGIC + n.ljust(12, b'\0')
                                          + struct.pack('<II', len(img), h)
                                          + bytes(8))
    return img


def unpack(img):
    """image bytes -> [(name, bytes)]; raises ValueError on any damage."""
    if img[:4] != MAGIC:
        raise ValueError('not a level pack')
    ver, n, size, dsum = struct.unpack_from('<HHII', img, 4)
    dirb = img[16:16 + 16 * n]
    if ver != VERSION or not 0 < n <= MAX_SLOTS or size > len(img) \
            or fnv(dirb) != dsum:
        raise ValueError('bad pack header')
    out = []
    for i in range(n):
        ofs, ln, s, name = struct.unpack_from('<III4s', dirb, 16 * i)
        data = img[ofs:ofs + ln]
        if ofs % 64 or ofs + ln > size or fnv(data) != s:
            raise ValueError('level %d damaged' % i)
        out.append((name.rstrip(b'\0').decode('ascii'), data))
    return out


def main(argv):
    if len(argv) == 2 and argv[0] == '--stamp':
        with open(argv[1], 'rb') as f:
            img = bytearray(f.read())
        import os
        stamp(img, os.path.basename(argv[1]))
        with open(argv[1], 'wb') as f:
            f.write(img)
        print('%s: stamped %r, %d bytes, id %08x' % (argv[1], os.path.basename(argv[1]).upper(),
              len(img), struct.unpack_from('<I', img, STAMP_AT + 20)[0]))
        return 0
    if len(argv) == 2 and argv[0] == '--list':
        with open(argv[1], 'rb') as f:
            img = f.read()
        for i, (name, data) in enumerate(unpack(img)):
            print('slot %d  %-4s  %8d bytes' % (i, name, len(data)))
        print('%d bytes, pack OK' % len(img))
        return 0
    if len(argv) < 2:
        print(__doc__, file=sys.stderr)
        return 2
    levels = []
    for a in argv[1:]:
        name, path = a.split('=', 1)
        with open(path, 'rb') as f:
            levels.append((name, f.read()))
    img = bytearray(pack(levels))
    unpack(img)
    import os
    stamp(img, os.path.basename(argv[0]))
    with open(argv[0], 'wb') as f:
        f.write(img)
    print('%s: %d levels, %d bytes (%.1f MB REU needed)' %
          (argv[0], len(levels), len(img), len(img) / 1048576))
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
