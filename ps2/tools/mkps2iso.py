#!/usr/bin/env python3
"""Build a minimal PS2 DVD image (.iso, 2048-byte sectors) from loose files.

usage: mkps2iso.py OUT.iso VOLUME_ID FILE[=ISO_NAME] ...
Files go in the root directory (ISO9660 level 1 names), or one directory
down when ISO_NAME is DIR/NAME (games keep their modules in a MODULES folder). The root directory
is given 64 KB: PCSX2 tells a CD image from a DVD image by the bytes of the
root directory's size field, and this size reads as a DVD.
"""
import sys, os, struct, time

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
    ROOT_SIZE = 65536   # 32 sectors; see the note at the top
    PT_LBA = 257        # PS2 DVDs keep the path table here; the IOP's CD/DVD driver relies on it
    root_lba = PT_LBA + 2
    lba = root_lba + ROOT_SIZE // 2048
    subdirs = sorted({n.split('/')[0] for n, _ in files if '/' in n})
    sub_lba = {}
    for d in subdirs:                       # one sector each
        sub_lba[d] = lba; lba += 1
    placed = []
    for name, data in files:
        placed.append((name, data, lba))
        lba += max(1, (len(data) + 2047) // 2048)
    total = lba + 16
    root = dirrec(root_lba, ROOT_SIZE, b'\x00', True) + dirrec(root_lba, ROOT_SIZE, b'\x01', True)
    entries = [(d, 2048, sub_lba[d], True) for d in subdirs]
    entries += [(n, len(data), flba, False) for n, data, flba in placed if '/' not in n]
    for name, size, flba, isdir in sorted(entries):
        root += dirrec(flba, size, name, isdir)
    assert len(root) <= 2048
    subrec = {}
    for d in subdirs:
        r = dirrec(sub_lba[d], 2048, b'\x00', True) + dirrec(root_lba, ROOT_SIZE, b'\x01', True)
        for n, data, flba in placed:
            if n.startswith(d + '/'):
                r += dirrec(flba, len(data), n.split('/', 1)[1], False)
        assert len(r) <= 2048
        subrec[d] = r
    def ptrec(lba_, name, parent, big):
        n = name.encode() if isinstance(name, str) else name
        r = bytes([len(n), 0]) + struct.pack('>I' if big else '<I', lba_) + struct.pack('>H' if big else '<H', parent) + n
        return r + (b'\x00' if len(n) & 1 else b'')
    pt_l = ptrec(root_lba, b'\x00', 1, False) + b''.join(ptrec(sub_lba[d], d, 1, False) for d in subdirs)
    pt_m = ptrec(root_lba, b'\x00', 1, True) + b''.join(ptrec(sub_lba[d], d, 1, True) for d in subdirs)
    pvd = bytearray(2048)
    pvd[0:8] = b'\x01CD001\x01\x00'
    pvd[8:40] = b'PLAYSTATION'.ljust(32)
    pvd[40:72] = volid.upper().encode().ljust(32)
    pvd[80:88] = both32(total)
    pvd[120:124] = both16(1); pvd[124:128] = both16(1); pvd[128:132] = both16(2048)
    pvd[132:140] = both32(len(pt_l))
    pvd[140:144] = struct.pack('<I', PT_LBA); pvd[148:152] = struct.pack('>I', PT_LBA + 1)
    pvd[156:190] = dirrec(root_lba, ROOT_SIZE, b'\x00', True)
    for off, ln in ((190, 128), (318, 128), (446, 128), (574, 128), (702, 37), (739, 37), (776, 37)):
        pvd[off:off + ln] = b' ' * ln
    pvd[318:318 + 32] = b'ORION.FRJOGA.COM'.ljust(32)
    for off in (813, 830, 847, 864):
        pvd[off:off + 17] = b'0' * 16 + b'\x00'
    pvd[813:829] = time.strftime('%Y%m%d%H%M%S00', time.gmtime()).encode()
    pvd[881] = 1
    sec = lambda d: d.ljust(2048, b'\x00')
    with open(out, 'wb') as f:
        f.write(b'\x00' * 2048 * 16)
        f.write(sec(bytes(pvd))); f.write(sec(b'\xffCD001\x01'))
        f.write(b'\x00' * 2048 * (PT_LBA - 18))
        f.write(sec(pt_l)); f.write(sec(pt_m)); f.write(root.ljust(ROOT_SIZE, b'\x00'))
        for d in subdirs:
            f.write(sec(subrec[d]))
        for name, data, flba in placed:
            n = max(1, (len(data) + 2047) // 2048)
            f.write(data.ljust(n * 2048, b'\x00'))
        f.write(b'\x00' * 2048 * 16)
    print('wrote', out, total, 'sectors')

if __name__ == '__main__':
    main()
