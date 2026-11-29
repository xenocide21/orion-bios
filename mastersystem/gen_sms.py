#!/usr/bin/env python3
"""Generate the Orion Master System boot-screen data (WLA-Z80 source: data.inc).

Mode 4: 256x192, 8x8 tiles at 4 bits per pixel, name table at $3800.
Background colour indices: 1 = lines, 2/3 = dust, 4-6 = ORION wordmark,
7 = URL. Stars are sprites (no flipping on the SMS, so all quadrants are
stored), in three colour sets: normal, flash, twinkle.
"""
import os, math, random
import numpy as np
from PIL import Image, ImageDraw, ImageFont

HERE = os.path.dirname(os.path.abspath(__file__))
PREV = os.path.join(HERE, 'preview'); os.makedirs(PREV, exist_ok=True)
FONT = '/usr/share/fonts/truetype/google-fonts/ofl/montserrat/Montserrat[wght].ttf'
W, H = 256, 192
NT = 0x3800

STARS = [(9, 6, 2.4), (31, 8, 2.2), (31, 33, 2.6), (11, 34, 2.2),
         (16, 20, 1.8), (20, 19.4, 1.8), (24, 18.8, 1.8)]
LINES = [(0, 4), (1, 6), (4, 3), (6, 2)]
STAR_FRAMES = [36, 50, 64, 78, 96, 104, 112]
S, CX, CY = 3.25, 128, 62
def pos(i):
    mx, my, _ = STARS[i]
    return CX + (mx - 20) * S, CY + (my - 20) * S

tiles = [bytes(32)]          # tile 0 = blank
tindex = {tiles[0]: 0}
def tile4(px):               # 8x8 indices 0-15 -> 32 bytes (4 planes per row)
    out = bytearray()
    for r in range(8):
        for p in range(4):
            out.append(sum(((px[r][c] >> p) & 1) << (7 - c) for c in range(8)))
    return bytes(out)
def add(px):
    t = tile4(px)
    if t not in tindex:
        tindex[t] = len(tiles); tiles.append(t)
    return tindex[t]

# ---------------- lines: progressive reveal, per tile cell
def raster(x0, y0, x1, y1):
    n = int(max(abs(x1 - x0), abs(y1 - y0))) + 1
    return [(int(round(x0 + (x1 - x0) * k / n)), int(round(y0 + (y1 - y0) * k / n)), k / n) for k in range(n + 1)]
cells, linepx = {}, {}
for li, (a, b) in enumerate(LINES):
    (x0, y0), (x1, y1) = pos(a), pos(b)
    d = {}
    for x, y, t in raster(x0, y0, x1, y1):
        c = d.setdefault((x // 8, y // 8), {'px': set(), 't': t})
        c['px'].add((x % 8, y % 8)); c['t'] = min(c['t'], t)
    linepx[li] = d
REVEAL = [0, 0, 18, 18]
events = sorted((REVEAL[li] + int(info['t'] * 17), li, cell) for li in range(4) for cell, info in linepx[li].items())
reveal = []
for fr, li, cell in events:
    s = cells.setdefault(cell, set()); s.add(li)
    px = [[0] * 8 for _ in range(8)]
    for l in s:
        for (x, y) in linepx[l].get(cell, {'px': set()})['px']:
            px[y][x] = 1
    reveal.append((fr, NT + (cell[1] * 32 + cell[0]) * 2, add(px)))

# ---------------- text
def render(text, size, weight, track, ss=4):
    f = ImageFont.truetype(FONT, size * ss)
    try: f.set_variation_by_axes([weight])
    except Exception: pass
    adv = [f.getlength(c) for c in text]
    tw = int(sum(adv) + track * ss * (len(text) - 1) + 16 * ss)
    asc, desc = f.getmetrics()
    img = Image.new('L', (tw, asc + desc + 8 * ss), 0)
    d = ImageDraw.Draw(img); x = 8 * ss
    for c, a in zip(text, adv):
        d.text((x, 4 * ss), c, font=f, fill=255); x += a + track * ss
    img = img.crop(img.getbbox())
    return np.asarray(img.resize(((img.width + ss - 1) // ss, (img.height + ss - 1) // ss), Image.LANCZOS), np.float32) / 255

runs = []
def place(arr, x0, y0, mapper):
    h, w = arr.shape
    big = np.zeros((H, W), np.float32); big[y0:y0 + h, x0:x0 + w] = arr
    for ty in range(y0 // 8, (y0 + h + 7) // 8):
        row = []
        for tx in range(x0 // 8, (x0 + w + 7) // 8):
            cell = big[ty * 8:ty * 8 + 8, tx * 8:tx * 8 + 8]
            px = mapper(cell)
            row.append(add(px.tolist()) if px.any() else 0)
        runs.append((NT + (ty * 32 + x0 // 8) * 2, row))
title = render('ORION', 25, 620, 7)
TY = 122
place(title, (W - title.shape[1]) // 2, TY, lambda c: np.where(c < 0.18, 0, 4 + np.digitize(c, [0.45, 0.75])).astype(int))
url = render('orion.frjoga.com', 10, 560, 0.6, ss=6)
UY = 156
place(url, (W - url.shape[1]) // 2, UY, lambda c: np.where(c >= 0.42, 7, 0).astype(int))

# ---------------- dust
rng = random.Random(0x0b0d1a)
busy = set(cells)
for addr, row in runs:
    a = (addr - NT) // 2
    for i in range(len(row)): busy.add(((a + i) % 32, (a + i) // 32))
for i in range(7):
    x, y = pos(i); busy |= {(int(x) // 8 + dx, int(y) // 8 + dy) for dx in (-1, 0, 1) for dy in (-1, 0, 1)}
dust = []
while len(dust) < 40:
    cx, cy = rng.randrange(1, 31), rng.randrange(1, 23)
    if (cx, cy) in busy or any(abs(cx - a) + abs(cy - b) < 3 for a, b in dust): continue
    dust.append((cx, cy))
for (cx, cy) in dust:
    px = [[0] * 8 for _ in range(8)]
    px[rng.randrange(1, 7)][rng.randrange(1, 7)] = 2 + rng.randrange(2)
    runs.append((NT + (cy * 32 + cx) * 2, [add(px)]))

# ---------------- star sprites: big 16x16 (4 tiles) and small 8x8, 3 colour sets
def glow(size, rc, rh):
    c = (size - 1) / 2; a = np.zeros((size, size), int)
    for y in range(size):
        for x in range(size):
            dx, dy = x - c, y - c; r = math.hypot(dx, dy)
            v = math.exp(-(r / rc) ** 2) + 0.55 * math.exp(-(r / rh) ** 2)
            v += 0.7 * (math.exp(-(dy / 0.6) ** 2) + math.exp(-(dx / 0.6) ** 2)) * math.exp(-(r / (size * 0.42)) ** 2)
            a[y, x] = 3 if v > 0.9 else 2 if v > 0.45 else 1 if v > 0.18 else 0
    return a
big = glow(15, 1.6, 4.0)
big16 = np.zeros((16, 16), int); big16[0:15, 0:15] = big
small = glow(7, 1.0, 2.2)
small8 = np.zeros((8, 8), int); small8[0:7, 0:7] = small
SPR_FIRST = len(tiles)
for setno in range(3):              # colour indices 1-3, 4-6, 7-9
    m = lambda a: np.where(a > 0, a + 3 * setno, 0)
    for q in range(4):
        qy, qx = divmod(q, 2)
        tiles.append(tile4(m(big16[qy * 8:qy * 8 + 8, qx * 8:qx * 8 + 8]).tolist()))
    tiles.append(tile4(m(small8).tolist()))
print('tiles', len(tiles), 'reveal', len(reveal))

# ---------------- audio (SN76489): N = 3579545 / (32 f)
def N(hz): return max(1, min(1023, round(3579545 / (32 * hz))))
ev = []
def E(f, ch, n, vol, dvol=0): ev.append((f, ch, n, vol, dvol & 0xFF))
NOTES = [587.3, 740.0, 880.0, 1174.7, 1318.5, 1480.0, 1760.0]
for f, hz in zip(STAR_FRAMES, NOTES):
    E(f, 0, N(hz), 120, -4)
    E(f + 3, 1, N(hz * 2), 40, -3)
HIT = 195
E(150, 3, 0x07, 0, +2)                  # white noise clocked by tone 2 ...
E(150, 2, N(200), 0)                    # ... (tone 2 itself silent)
for k, f in enumerate(range(152, HIT, 2)):
    E(f, 2, N(200 * 2 ** (k / 21 * 3)), 0xFF)
E(150, 0, N(220), 0, +2)
for k, f in enumerate(range(153, HIT, 3)):
    E(f, 0, N(220 * 2 ** (k / 14 * 2)), 0xFF)
E(HIT, 1, N(110), 120, -2)              # low boom
E(HIT, 3, 0x04, 120, -4)                # crash (white noise, high rate)
E(HIT, 0, N(587.3), 100, -1)            # D5 + A4 chord
E(HIT, 2, N(440.0), 90, -1)
for k, hz in enumerate([1174.7, 1480.0, 1760.0, 2349.3, 2793.8]):
    E(HIT + 20 + k * 5, 1, N(hz), 96, -6)
ev.sort(key=lambda e: e[0])

# ---------------- preview
pal = {1: (170, 85, 0), 2: (85, 85, 85), 3: (170, 170, 170), 4: (170, 85, 0), 5: (255, 170, 0), 6: (255, 255, 85), 7: (85, 170, 255)}
pv = np.zeros((H, W, 3), np.uint8)
def blit(addr, t):
    a = (addr - NT) // 2; tx, ty = a % 32, a // 32
    d = tiles[t]
    for r in range(8):
        for c in range(8):
            v = sum(((d[r * 4 + p] >> (7 - c)) & 1) << p for p in range(4))
            if v: pv[ty * 8 + r, tx * 8 + c] = pal.get(v, (255, 255, 255))
for fr, addr, t in reveal: blit(addr, t)
for addr, row in runs:
    for i, t in enumerate(row):
        if t: blit(addr + 2 * i, t)
for i in range(7):
    x, y = pos(i); x, y = int(round(x)), int(round(y))
    g = big16 if i < 4 else small8; s = g.shape[0]
    for yy in range(s):
        for xx in range(s):
            if g[yy, xx]: pv[y - s // 2 + yy, x - s // 2 + xx] = [(0, 0, 0), (255, 85, 0), (255, 170, 85), (255, 255, 255)][g[yy, xx]]
Image.fromarray(pv).resize((W * 3, H * 3), Image.NEAREST).save(os.path.join(PREV, 'screen.png'))

# ---------------- emit
def db(vals):
    return '\n'.join('.DB ' + ','.join('$%02X' % v for v in vals[i:i + 16]) for i in range(0, len(vals), 16))
L = ['; Generated by gen_sms.py - do not edit.']
L.append('.DEFINE NUM_TILES %d' % len(tiles))
L.append('.DEFINE SPR_FIRST %d' % SPR_FIRST)
L.append('.SECTION "data" FREE')
L.append('Tiles:'); L.append(db(b''.join(tiles)))
rs = []
for addr, row in runs:
    while row and row[0] == 0: addr += 2; row = row[1:]
    while row and row[-1] == 0: row = row[:-1]
    if row: rs += [addr & 0xFF, addr >> 8, len(row)] + row
rs += [0, 0]
L.append('Runs:   ; VRAM address lo, hi, count, tiles... (0,0 = end)'); L.append(db(rs))
rv = []
for fr, addr, t in reveal: rv += [fr, addr & 0xFF, addr >> 8, t]
rv += [0xFF]
L.append('Reveal: ; frame after the lines start, VRAM lo, hi, tile'); L.append(db(rv))
st = []
for i in range(7):
    x, y = pos(i); st += [int(round(x)), int(round(y)), 1 if i < 4 else 0]
L.append('Stars:  ; x, y (centre), big'); L.append(db(st))
L.append('AudioEvents: ; frame lo, hi, channel, N lo, N hi, volume ($FF = keep), delta')
for (f, ch, n, v, dv) in ev:
    L.append('.DB $%02X,$%02X,%d,$%02X,$%02X,$%02X,$%02X' % (f & 255, f >> 8, ch, n & 255, n >> 8, v, dv))
L.append('.DB $FF,$FF')
L.append('.ENDS')
open(os.path.join(HERE, 'data.inc'), 'w').write('\n'.join(L) + '\n')
print('audio events', len(ev))
