#!/usr/bin/env python3
"""Pull the boot area out of a Sega CD data track, to read a game's IP and SP.

  disc_extract.py TRACK OUTPREFIX

TRACK is a .iso (2048-byte sectors) or a raw .bin data track (2352-byte
sectors, MODE1/2352). Writes OUTPREFIX_data.bin (the first 48 sectors of user
data), OUTPREFIX_ip.bin (the 32 KB main CPU initial program the BIOS copies to
$FF0000, from disc $200) and OUTPREFIX_sp.bin (the sub CPU program the BIOS
loads at $6000), and prints the header fields.

These are a game's own files; keep the outputs out of the repository.
"""
import os
import struct
import sys


def main():
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    src, pre = sys.argv[1], sys.argv[2]
    size = os.path.getsize(src)
    raw = not src.lower().endswith('.iso') and size % 2352 == 0
    out = bytearray()
    with open(src, 'rb') as f:
        for _ in range(48):
            if raw:
                s = f.read(2352)
                out += s[16:16 + 2048]
            else:
                out += f.read(2048)
    open(pre + '_data.bin', 'wb').write(out)
    ipo, ips, _, _, spo, sps = struct.unpack('>6I', out[0x30:0x48])
    print('header', bytes(out[:16]), 'region', bytes(out[0x1F0:0x1F3]))
    print('IP offset', hex(ipo), 'size', hex(ips), ' SP offset', hex(spo), 'size', hex(sps))
    open(pre + '_ip.bin', 'wb').write(out[0x200:0x200 + 0x8000])
    open(pre + '_sp.bin', 'wb').write(out[spo:spo + sps])


if __name__ == '__main__':
    main()
