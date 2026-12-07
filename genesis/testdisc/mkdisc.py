#!/usr/bin/env python3
"""Build the Orion-CD-Bios test disc: a 2048-byte-sector ISO image plus a .cue.

  mkdisc.py ip.bin sp.bin out.iso

Layout (sectors of 2048 bytes):
  0      boot header ($000), IP from $200
  1      rest of the IP area ($800-$FFF)
  2-15   SP from $1000
  32-59  test pattern: 16-bit word k of sector s = (s*1024 + k) ^ $A5C3
  64     end
The disc carries no security code and no third-party data.
"""
import sys, struct, os
ip = open(sys.argv[1], 'rb').read()
sp = open(sys.argv[2], 'rb').read()
out = sys.argv[3]
assert len(ip) <= 0xE00, 'IP too big'
assert len(sp) <= 0x7000, 'SP too big'
img = bytearray(64 * 2048)
def put(ofs, b): img[ofs:ofs + len(b)] = b
def pad(s, n): return s.encode('ascii').ljust(n, b' ')
put(0x000, pad('SEGADISCSYSTEM', 16))
put(0x010, pad('ORIONTEST', 11) + b'\x00')
put(0x01C, struct.pack('>HH', 0x0100, 0x0001))
put(0x020, pad('ORION TEST', 11) + b'\x00')
put(0x02C, struct.pack('>HH', 0x0100, 0x0000))
put(0x030, struct.pack('>LLLL', 0x800, 0x800, 0, 0))
put(0x040, struct.pack('>LLLL', 0x1000, len(sp), 0, 0))
put(0x100, pad('ORION TEST DISC', 16))
put(0x110, pad('(C)ORION 2026', 16))
put(0x120, pad('ORION-CD-BIOS TEST DISC', 48))
put(0x150, pad('ORION-CD-BIOS TEST DISC', 48))
put(0x180, pad('GM 00000000-00', 16))
put(0x190, pad('J', 16))
put(0x1F0, pad('JUE', 16))
put(0x200, ip)
assert img[0x20B] not in (0x64, 0xA1), 'byte $20B would make emulators guess EU/JP region'
put(0x1000, sp)
for s in range(32, 60):
    put(s * 2048, b''.join(struct.pack('>H', ((s * 1024 + k) & 0xFFFF) ^ 0xA5C3) for k in range(1024)))
open(out, 'wb').write(img)
cue = os.path.splitext(out)[0] + '.cue'
open(cue, 'w').write('FILE "%s" BINARY\n  TRACK 01 MODE1/2048\n    INDEX 01 00:00:00\n' % os.path.basename(out))
print('wrote', out, len(img), 'bytes, IP', len(ip), 'SP', len(sp))
