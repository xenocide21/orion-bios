#!/usr/bin/env python3
"""Pack the Orion PS2 BIOS ROM image (4 MB) from its parts.

ROM file system (ROMDIR): 16-byte entries {name[10], extinfo_size u16,
size u32}. The first file, RESET, starts at offset 0 and holds the reset
code; the ROMDIR table itself is the second file. Files follow each other
in table order, each padded to 16 bytes.
usage: mkrom.py out.bin RESET=reset.bin ROMVER=romver.txt NAME=file ...
"""
import sys, struct
out = sys.argv[1]
files = []
for spec in sys.argv[2:]:
    name, path = spec.split('=', 1)
    files.append((name, open(path, 'rb').read()))
assert files[0][0] == 'RESET'
names = [files[0][0], 'ROMDIR'] + [n for n, _ in files[1:]]
datas = [files[0][1], None] + [d for _, d in files[1:]]
romdir_size = 16 * (len(names) + 1)       # + terminating zero entry
def pad16(b): return b + b'\0' * (-len(b) % 16)
table = b''
for n, d in zip(names, datas):
    size = romdir_size if d is None else len(d)
    table += n.encode().ljust(10, b'\0') + struct.pack('<HI', 0, size)
table += bytes(16)
datas[1] = table
img = b''.join(pad16(d) for d in datas)
assert len(img) <= 4 * 1024 * 1024, 'ROM too large'
img = img.ljust(4 * 1024 * 1024, b'\xff')
open(out, 'wb').write(img)
off = 0
for n, d in zip(names, datas):
    print('%-10s %08X %8d' % (n, off, len(d))); off += len(pad16(d))
