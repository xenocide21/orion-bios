#!/usr/bin/env python3
"""List the IOP modules in an IOP RAM dump (test rig --vramdump) by walking
LOADCORE's module chain from SYSMEM's header at 0x800. Optional: an address
to look up."""
import struct, sys
d = open(sys.argv[1], 'rb').read()
w = lambda a: struct.unpack_from('<I', d, a & 0x1FFFFF)[0]
def cstr(a):
    a &= 0x1FFFFF; e = d.index(b'\0', a); return d[a:e].decode('latin1')
look = int(sys.argv[2], 16) if len(sys.argv) > 2 else None
a, seen = 0x800, 0
while a and seen < 80:
    nxt, name, ver = w(a), w(a + 4), w(a + 8) & 0xFFFF
    text, ts, ds, bs = w(a + 0x18), w(a + 0x1C), w(a + 0x20), w(a + 0x24)
    end = text + ts + ds + bs
    mark = ''
    if look is not None and text <= look < end: mark = '   <-- %x is +%x' % (look, look - text)
    print('%-12s %08x-%08x v%04x%s' % (cstr(name) if name else '?', text, end, ver, mark))
    a, seen = nxt, seen + 1
