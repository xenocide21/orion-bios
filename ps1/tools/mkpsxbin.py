#!/usr/bin/env python3
"""Build a minimal PlayStation data disc (MODE2/2352 .bin + .cue) from loose files.

usage: mkpsxbin.py OUT_BASENAME VOLUME_ID FILE[=ISO_NAME] ...
Files go in the root directory. Sectors are Mode 2 Form 1 with real EDC/ECC,
so the image is valid for emulators and for burning.
"""
import sys, os, struct, time

# ---------- EDC / ECC (CD-ROM, as in ECMA-130) ----------
EDC = []
for i in range(256):
    e = i
    for _ in range(8):
        e = (e >> 1) ^ (0xD8018001 if e & 1 else 0)
    EDC.append(e)
F = [0] * 256; B = [0] * 256
for i in range(256):
    j = (i << 1) ^ (0x11D if i & 0x80 else 0)
    F[i] = j & 0xFF
    B[i ^ j & 0xFF] = i

def edc(data):
    e = 0
    for b in data:
        e = (e >> 8) ^ EDC[(e ^ b) & 0xFF]
    return e

def ecc_compute(sec, major_count, minor_count, major_mult, minor_inc, dest):
    size = major_count * minor_count
    for major in range(major_count):
        index = (major >> 1) * major_mult + (major & 1)
        a = b = 0
        for _ in range(minor_count):
            t = sec[12 + index]
            index += minor_inc
            if index >= size: index -= size
            a ^= t; b ^= t; a = F[a]
        a = B[F[a] ^ b]
        sec[dest + major] = a
        sec[dest + major + major_count] = a ^ b

def bcd(n): return ((n // 10) << 4) | (n % 10)

def make_sector(lba, data, submode):
    s = bytearray(2352)
    s[0:12] = b'\x00' + b'\xff' * 10 + b'\x00'
    a = lba + 150
    s[12:16] = bytes([bcd(a // 4500), bcd(a // 75 % 60), bcd(a % 75), 2])
    sub = bytes([0, 0, submode, 0])
    s[16:24] = sub + sub
    s[24:24 + 2048] = data.ljust(2048, b'\x00')
    s[2072:2076] = struct.pack('<I', edc(s[16:2072]))
    hdr = s[12:16]; s[12:16] = b'\x00\x00\x00\x00'   # Mode 2: ECC over zeroed header
    ecc_compute(s, 86, 24, 2, 86, 2076)
    ecc_compute(s, 52, 43, 86, 88, 2076 + 172)
    s[12:16] = hdr
    return bytes(s)

# ---------- ISO9660 ----------
def both16(n): return struct.pack('<H', n) + struct.pack('>H', n)
def both32(n): return struct.pack('<I', n) + struct.pack('>I', n)
def dtime():
    t = time.gmtime()
    return bytes([t.tm_year - 1900, t.tm_mon, t.tm_mday, t.tm_hour, t.tm_min, t.tm_sec, 0])

def dirrec(lba, size, name, isdir):
    n = name if isinstance(name, bytes) else name.encode()
    l = 33 + len(n); l += l & 1
    r = bytes([l, 0]) + both32(lba) + both32(size) + dtime() + bytes([2 if isdir else 0, 0, 0]) + both16(1) + bytes([len(n)]) + n
    return r.ljust(l, b'\x00')

def main():
    out, volid = sys.argv[1], sys.argv[2]
    files = []
    for spec in sys.argv[3:]:
        path, _, name = spec.partition('=')
        name = (name or os.path.basename(path)).upper()
        if ';' not in name: name += ';1'
        files.append((name, open(path, 'rb').read()))
    files.sort(key=lambda f: f[0])
    # layout: 16 PVD, 17 terminator, 18 L-path, 19 M-path, 20 root dir, 22+ files
    root_lba = 20
    lba = 22
    placed = []
    for name, data in files:
        placed.append((name, data, lba))
        lba += max(1, (len(data) + 2047) // 2048)
    total = lba + 150  # pad so drives don't read off the end
    root = dirrec(root_lba, 2048, b'\x00', True) + dirrec(root_lba, 2048, b'\x01', True)
    for name, data, flba in placed:
        root += dirrec(flba, len(data), name, False)
    assert len(root) <= 2048
    pt_l = bytes([1, 0]) + struct.pack('<I', root_lba) + struct.pack('<H', 1) + b'\x00\x00'
    pt_m = bytes([1, 0]) + struct.pack('>I', root_lba) + struct.pack('>H', 1) + b'\x00\x00'
    pvd = bytearray(2048)
    pvd[0:8] = b'\x01CD001\x01\x00'
    pvd[8:40] = b'PLAYSTATION'.ljust(32)
    pvd[40:72] = volid.upper().encode().ljust(32)
    pvd[80:88] = both32(total)
    pvd[120:124] = both16(1); pvd[124:128] = both16(1); pvd[128:132] = both16(2048)
    pvd[132:140] = both32(len(pt_l))
    pvd[140:144] = struct.pack('<I', 18); pvd[148:152] = struct.pack('>I', 19)
    pvd[156:190] = dirrec(root_lba, 2048, b'\x00', True)
    for off, ln in ((190, 128), (318, 128), (446, 128), (574, 128), (702, 37), (739, 37), (776, 37)):
        pvd[off:off + ln] = b' ' * ln
    pvd[318:318 + 32] = b'ORION.FRJOGA.COM'.ljust(32)
    for off in (813, 830, 847, 864):
        pvd[off:off + 17] = b'0' * 16 + b'\x00'
    pvd[813:829] = time.strftime('%Y%m%d%H%M%S00', time.gmtime()).encode()
    pvd[881] = 1
    pvd[1024 + 141:1024 + 149] = b'CD-XA001'  # XA signature PlayStation discs carry
    term = b'\xffCD001\x01'
    with open(out + '.bin', 'wb') as f:
        for i in range(16): f.write(make_sector(i, b'', 0x08 if i else 0x08))
        f.write(make_sector(16, bytes(pvd), 0x09))
        f.write(make_sector(17, term, 0x89))
        f.write(make_sector(18, pt_l, 0x89))
        f.write(make_sector(19, pt_m, 0x89))
        f.write(make_sector(20, root, 0x89))
        f.write(make_sector(21, b'', 0x08))
        cur = 22
        for name, data, flba in placed:
            n = max(1, (len(data) + 2047) // 2048)
            for k in range(n):
                f.write(make_sector(cur, data[k * 2048:(k + 1) * 2048], 0x89 if k == n - 1 else 0x08)); cur += 1
        while cur < total:
            f.write(make_sector(cur, b'', 0x08)); cur += 1
    with open(out + '.cue', 'w') as f:
        f.write(f'FILE "{os.path.basename(out)}.bin" BINARY\n  TRACK 01 MODE2/2352\n    INDEX 01 00:00:00\n')
    print('wrote', out + '.bin', total, 'sectors')

if __name__ == '__main__':
    main()
