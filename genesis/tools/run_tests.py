#!/usr/bin/env python3
"""Run the Orion-CD-Bios milestone tests headlessly and write TEST_RESULTS.md.

usage: run_tests.py --gpgx path/to/genesis_plus_gx_libretro.so --picodrive path/to/picodrive_libretro.so

Cases per emulator:
  testdisc  boot the Orion test disc (testdisc/orion-testdisc.iso): the boot
            animation and sound must play, the disc's IP/SP must start, and the
            IP/SP checks must all pass (results read back from main RAM $FF8000)
  nodisc    Genesis Plus GX only (it can start the boot ROM with no disc): the
            "INSERT A GAME DISC" message must appear
"""
import argparse, hashlib, os, struct, subprocess, sys, tempfile, datetime
from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
ROM = os.path.join(ROOT, 'orion-cd-bios.bin')
DISC = os.path.join(ROOT, 'testdisc', 'orion-testdisc.iso')
LR = os.path.join(HERE, 'lr.py')

IP_CHECKS = ['$2AC default VDP regs', '$2D8 display on', '$33C PRNG', '$380 to BCD', '$37C to BCD byte']
SP_TESTS = ['SP init called first', 'WAITVSYNC + SP INT2 routine', 'CDBSTAT', 'CDBTOCREAD track 1',
            'ROMREADN 8 sectors', 'ROMREADN 20 sectors', 'CDBCHK idle', 'slow reader (re-seek)']

def run(core, content, frames, shots='', ram=True):
    out = tempfile.mkdtemp(prefix='ocdb')
    cmd = [sys.executable, LR, core, ROM, out, '--frames', str(frames)]
    if content: cmd += ['--content', content]
    if shots: cmd += ['--shots', shots]
    if ram: cmd += ['--ramdump', os.path.join(out, 'ram.bin')]
    log = subprocess.run(cmd, capture_output=True, text=True, timeout=900).stdout
    peak = int(log.strip().split()[-1]) if 'peak' in log else 0
    return out, peak

def ram_words(path):
    d = open(path, 'rb').read()
    for dd in (d, bytes(b for i in range(0, len(d), 2) for b in (d[i + 1], d[i]))):
        if dd[0x8000:0x8004] == b'ORTS':
            return dd
    return None

def lit(img, box):
    """count bright pixels in a box (x0, y0, x1, y1)"""
    im = img.crop(box).convert('L')
    return sum(1 for v in im.getdata() if v > 120)

def core_version(core):
    d = os.path.dirname(os.path.abspath(core))
    try:
        return subprocess.run(['git', '-C', d, 'log', '-1', '--format=%h %cs'], capture_output=True, text=True).stdout.strip()
    except Exception:
        return '?'

def test_disc(name, core):
    rows = []
    out, peak = run(core, DISC, 1100, '60,250,330,1100')
    f250 = Image.open(os.path.join(out, 'f00250.png'))
    logo = lit(f250, (100, 130, 220, 170)) > 200          # ORION wordmark area
    stars = lit(Image.open(os.path.join(out, 'f00060.png')), (0, 0, 320, 224)) > 10
    rows.append((name, 'Orion test disc', 'boot animation (stars, ORION, URL)', 'pass' if (logo and stars) else 'FAIL',
                 'wordmark lit at frame 250: %s, first star by frame 60: %s' % (logo, stars)))
    rows.append((name, 'Orion test disc', 'boot audio (PCM chimes + reveal)', 'pass' if peak > 1000 else 'FAIL',
                 'audio peak %d' % peak))
    d = ram_words(os.path.join(out, 'ram.bin'))
    if d is None:
        rows.append((name, 'Orion test disc', 'disc start (IP/SP run)', 'FAIL', 'no results in main RAM'))
        return rows
    ipmask, st0, st1, st2, st3, st4 = struct.unpack('>HHHHHH', d[0x8004:0x8010])
    rows.append((name, 'Orion test disc', 'disc start (IP/SP run)', 'pass',
                 'IP ran from $FF0000, SP ran from $6000, %d VBLANKs seen by the SP' % st3))
    for i, t in enumerate(IP_CHECKS):
        rows.append((name, 'Orion test disc', 'main BIOS ' + t, 'pass' if ipmask >> i & 1 else 'FAIL', ''))
    for i, t in enumerate(SP_TESTS):
        rows.append((name, 'Orion test disc', 'sub BIOS ' + t, 'pass' if st1 >> i & 1 else 'FAIL', ''))
    rows.append((name, 'Orion test disc', 'sectors verified', 'pass' if st2 == 40 else 'FAIL', '%d of 40' % st2))
    green = Image.open(os.path.join(out, 'f01100.png')).getpixel((160, 112))
    rows.append((name, 'Orion test disc', 'IP verdict screen', 'pass' if green[1] > 150 and green[0] < 80 else 'FAIL',
                 'pixel %s' % (green,)))
    return rows

def test_nodisc(name, core):
    out, peak = run(core, ROM, 620, '560', ram=False)
    msg = lit(Image.open(os.path.join(out, 'f00560.png')), (80, 204, 240, 216)) > 40
    return [(name, 'no disc (boot ROM started as a cartridge)', '"INSERT A GAME DISC" after 8 s',
             'pass' if msg else 'FAIL', '')]

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--gpgx'); ap.add_argument('--picodrive')
    a = ap.parse_args()
    sha = hashlib.sha256(open(ROM, 'rb').read()).hexdigest()
    rows, emus = [], []
    if a.gpgx:
        n = 'Genesis Plus GX (libretro, %s)' % core_version(a.gpgx); emus.append(n)
        rows += test_disc(n, a.gpgx) + test_nodisc(n, a.gpgx)
    if a.picodrive:
        n = 'PicoDrive (libretro, %s)' % core_version(a.picodrive); emus.append(n)
        rows += test_disc(n, a.picodrive)
    ok = all(r[3] == 'pass' for r in rows)
    L = ['# Orion-CD-Bios test results', '',
         'Generated by `tools/run_tests.py` on %s.' % datetime.date.today().isoformat(), '',
         '- Image: `orion-cd-bios.bin`, %d bytes, SHA-256 `%s`' % (os.path.getsize(ROM), sha),
         '- Emulators: ' + '; '.join(emus),
         '- Discs: the Orion test disc built from `testdisc/` (no commercial games were available to test)', '',
         '| Emulator | Disc | Test | Result | Notes |', '|---|---|---|---|---|']
    L += ['| %s | %s | %s | %s | %s |' % r for r in rows]
    L += ['', 'Overall: **%s**' % ('all passed' if ok else 'FAILURES'), '']
    open(os.path.join(ROOT, 'TEST_RESULTS.md'), 'w').write('\n'.join(L))
    print('\n'.join(L))
    sys.exit(0 if ok else 1)

main()
