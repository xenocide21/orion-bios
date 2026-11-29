#!/usr/bin/env python3
"""Build test .fds disk images for the Orion FDS BIOS.

usage: mkfds.py testgame.bin testgame.lst out.fds
Files on side A: PROGRAM ($6000, boot), VECTORS ($DFF6, boot), CHRDATA (PPU $0000, boot),
EXTRA ($7000, ID 5, loaded by the test at run time), PADDING (ID 9). Boot read file code = 2.
"""
import re, struct, sys

def disk_info(boot_code):
    b = bytearray([0x01]) + b'*NINTENDO-HVC*'
    b += bytes([0x00]) + b'ORT' + b' ' + bytes([0, 0, 0, 0, 0, boot_code]) + b'\xff' * 5
    b += bytes([0x26, 0x11, 0x26])                # date (BCD)
    b += bytes([0x49, 0x61, 0x00, 0x00, 0x02]) + bytes(5) + bytes([0x26, 0x11, 0x26])
    b += bytes([0x00, 0x80, 0x00, 0x00, 0x07, 0x00, 0x00, 0x00, 0x00])
    assert len(b) == 56, len(b)
    return bytes(b)

def file_blocks(num, fid, name, addr, ftype, data):
    hdr = bytes([0x03, num, fid]) + name.ljust(8).encode()[:8] + struct.pack('<HH', addr, len(data)) + bytes([ftype])
    return hdr + bytes([0x04]) + data

def main():
    prog = open(sys.argv[1], 'rb').read()
    lst = open(sys.argv[2]).read()
    def sym(n):
        m = re.search(r'^0?([0-9A-F]{4,5})\s+%s:' % n, lst, re.M)
        return int(m.group(1), 16)
    nmi, reset, irq = sym('Nmi'), sym('Reset'), sym('Irq')
    vectors = struct.pack('<HHHHH', nmi, nmi, nmi, reset, irq)
    chr_data = bytes([0x5A]) + bytes(range(1, 64))
    extra = bytes((i ^ 0xA5) for i in range(256))
    files = [
        (0, 'PROGRAM', 0x6000, 0, prog),
        (1, 'VECTORS', 0xDFF6, 0, vectors),
        (2, 'CHRDATA', 0x0000, 1, chr_data),
        (5, 'EXTRA', 0x7000, 0, extra),
        (9, 'PADDING', 0x7800, 0, bytes(32)),
    ]
    side = disk_info(2) + bytes([0x02, len(files)])
    for n, (fid, name, addr, t, data) in enumerate(files):
        side += file_blocks(n, fid, name, addr, t, data)
    side = side.ljust(65500, b'\0')
    out = b'FDS\x1a' + bytes([1]) + bytes(11) + side
    open(sys.argv[3], 'wb').write(out)
    print('wrote', sys.argv[3], 'reset vector $%04X' % reset)

main()
