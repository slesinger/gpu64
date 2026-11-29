# Copyright (c) 2026 Honza Slesinger. GPL-3.0-or-later (see LICENSE).
"""
The part of a C64 Ultimate a gpu64 program talks to besides gpu64 itself,
for runsim.py --c64u: the C64U's own REU ($DF00-$DF0A).

On a C64U the player loads the game's .reu into that REU from the C64U's
file browser before starting the game; `image` is that file (None: the REU
is on but holds nothing a game would recognise). sdk/gpu64_pack.inc reads
the file's stamp at $0F00 and moves it into C64 RAM with the REU's DMA.
"""


class C64U:
    def __init__(self, mem_write, mem_read, reu_size=16 << 20, image=None):
        self.mem_write = mem_write
        self.mem_read = mem_read
        self.reu = bytearray(reu_size) if reu_size else None
        self.reu_regs = bytearray(16)
        self.log = []                   # lines for the report
        self.reu_bytes = 0              # moved by the C64U REU's DMA
        if image and self.reu is not None:
            with open(image, 'rb') as f:
                data = f.read()
            data = data[:len(self.reu)]
            self.reu[:len(data)] = data
            self.log.append('REU preloaded with %s (%d bytes)' % (image, len(data)))

    def handles(self, off):
        return self.reu is not None and off <= 0x0A

    def read(self, off):
        return self.reu_regs[off]

    def write(self, off, val):
        self.reu_regs[off] = val
        if off == 1 and val & 0x80:
            self.reu_dma(val)

    def reu_dma(self, cmd):
        r = self.reu_regs
        c64 = r[2] | r[3] << 8
        reu = r[4] | r[5] << 8 | r[6] << 16
        n = (r[7] | r[8] << 8) or 0x10000
        kind = cmd & 3
        for i in range(n):
            a = (c64 + i) & 0xFFFF
            b = (reu + i) % len(self.reu)
            if kind == 1:
                self.mem_write(a, self.reu[b])
            elif kind == 0:
                self.reu[b] = self.mem_read(a)
        self.reu_bytes += n
        r[1] = cmd & 0x7F
