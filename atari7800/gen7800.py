#!/usr/bin/env python3
"""Generate the Orion Atari 7800 boot-screen data (WLA-DX source: gfx.inc).

MARIA draws 160A objects (4 pixels per byte, 2 bits per pixel) in 8-line
zones. Every visual element (each star, each line segment, the wordmark, the
URL, dust) is rasterised at 160x192, cut at zone boundaries into pieces,
deduplicated and packed into an atlas of 256 columns x 8 rows stored in pages
$F000-$F7FF (row r of a zone lives in page $F0 + 7 - r, as MARIA counts the
line offset down).
"""
import os, math, random
import numpy as np
from PIL import Image, ImageDraw, ImageFont

HERE = os.path.dirname(os.path.abspath(__file__))
PREV = os.path.join(HERE, 'preview'); os.makedirs(PREV, exist_ok=True)
FONT = '/usr/share/fonts/truetype/google-fonts/ofl/montserrat/Montserrat[wght].ttf'
W, H, ZH = 160, 192, 8
NZ = H // ZH
ASPECT = 1.6          # a 160-mode pixel is ~1.6x wider than tall on a 4:3 TV

STARS = [(9, 6, 2.4), (31, 8, 2.2), (31, 33, 2.6), (11, 34, 2.2),
         (16, 20, 1.8), (20, 19.4, 1.8), (24, 18.8, 1.8)]
LINES = [(0, 4), (1, 6), (4, 3), (6, 2)]
STAR_FRAMES = [36, 50, 64, 78, 96, 104, 112]
SY = 3.1; SX = SY / ASPECT; CX, CY = 80, 62
def pos(i):
    mx, my, _ = STARS[i]
    return CX + (mx - 20) * SX, CY + (my - 20) * SY

FRAME_LINES, FRAME_HIT, FRAME_URL = 124, 195, 217

# palettes used by objects (index into MARIA palettes 0-7)
PAL_STAR, PAL_LINE, PAL_WORD, PAL_URL = 0, 1, 2, 3

elements = []   # dict(img=2bit array HxW, pal, appear, star=index or -1)
def blank(): return np.zeros((H, W), np.uint8)

# stars
def glow(r_core, r_halo, size):
    c = (size - 1) / 2
    a = np.zeros((size, size * 2), np.uint8)   # double width canvas, squeezed later
    out = np.zeros((size, size), np.uint8)
    for y in range(size):
        for x in range(size):
            dx = (x - c) * ASPECT * 0.75; dy = y - c
            r = math.hypot(dx, dy)
            v = math.exp(-(r / r_core) ** 2) + 0.5 * math.exp(-(r / r_halo) ** 2)
            v += 0.6 * (math.exp(-(dy / 0.55) ** 2) * math.exp(-(abs(dx) / 3.2)) + math.exp(-(dx / 0.7) ** 2) * math.exp(-(abs(dy) / 3.5)))
            out[y, x] = 3 if v > 0.95 else 2 if v > 0.5 else 1 if v > 0.2 else 0
    return out
big = glow(1.3, 3.0, 9)
small = glow(0.9, 2.0, 5)
for i in range(7):
    x, y = pos(i); g = big if i < 4 else small
    img = blank(); s = g.shape[0]; x0 = int(round(x)) - s // 2; y0 = int(round(y)) - s // 2
    img[y0:y0 + s, x0:x0 + s] = np.maximum(img[y0:y0 + s, x0:x0 + s], g)
    elements.append(dict(img=img, pal=PAL_STAR, appear=STAR_FRAMES[i], star=i))

# lines, one element per zone-segment so they reveal progressively
REVEAL = [0, 0, 18, 18]
for li, (a, b) in enumerate(LINES):
    x0, y0 = pos(a); x1, y1 = pos(b)
    n = int(max(abs(x1 - x0), abs(y1 - y0)) * 2) + 1
    pts = [(x0 + (x1 - x0) * k / n, y0 + (y1 - y0) * k / n, k / n) for k in range(n + 1)]
    byzone = {}
    for (x, y, t) in pts:
        z = int(round(y)) // ZH
        byzone.setdefault(z, []).append((int(round(x)), int(round(y)), t))
    for z, ps in byzone.items():
        img = blank()
        for (x, y, t) in ps: img[y, x] = 1
        t0 = min(p[2] for p in ps)
        elements.append(dict(img=img, pal=PAL_LINE, appear=FRAME_LINES + REVEAL[li] + int(t0 * 17), star=-1))

# wordmark: render, squeeze horizontally for the wide pixels, 3 levels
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
    return img
t = render('ORION', 22, 640, 7)
th = 18
tw = round(t.width / t.height * th / ASPECT)
t = np.asarray(t.resize((tw, th), Image.LANCZOS), np.float32) / 255
q = np.digitize(t, [0.2, 0.5, 0.8]).astype(np.uint8)
TY = 120
img = blank(); x0 = (W - tw) // 2
img[TY:TY + th, x0:x0 + tw] = q
elements.append(dict(img=img, pal=PAL_WORD, appear=FRAME_HIT, star=-1))

# URL in a 3x5 pixel font (lowercase), colour 3
G = {
 'o': ['   ', '111', '1 1', '1 1', '111'], 'r': ['   ', '111', '1  ', '1  ', '1  '],
 'i': ['1', ' ', '1', '1', '1'], 'n': ['   ', '111', '1 1', '1 1', '1 1'],
 '.': [' ', ' ', ' ', ' ', '1'], 'f': [' 11', '1  ', '111', '1  ', '1  '],
 'j': ['  1', '   ', '  1', '  1', '  1', '11 '], 'g': ['   ', '111', '1 1', '111', '  1', '111'],
 'a': ['   ', '111', ' 11', '1 1', '111'], 'c': ['   ', '111', '1  ', '1  ', '111'],
 'm': ['     ', '11111', '1 1 1', '1 1 1', '1 1 1'],
}
url = 'orion.frjoga.com'
cols = []
for ch in url:
    g = G[ch]; w = len(g[0])
    for x in range(w):
        cols.append([1 if (r < len(g) and g[r][x] == '1') else 0 for r in range(6)])
    cols.append([0] * 6)
cols = cols[:-1]
UY = 147
img = blank(); ux = (W - len(cols)) // 2
for x, col in enumerate(cols):
    for r, v in enumerate(col):
        if v: img[UY + r, ux + x] = 3
elements.append(dict(img=img, pal=PAL_URL, appear=FRAME_URL, star=-1))

# dust: single pixels, colour 2 or 3 (they twinkle out of phase)
rng = random.Random(0x0b0d1a)
taken = np.zeros((H, W), bool)
for e in elements: taken |= e['img'] > 0
dust = blank(); n = 0
while n < 34:
    x, y = rng.randrange(4, W - 4), rng.randrange(4, H - 8)
    if taken[max(0, y - 6):y + 6, max(0, x - 4):x + 4].any(): continue
    dust[y, x] = 2 + (n & 1); taken[y, x] = True; n += 1
elements.append(dict(img=dust, pal=PAL_LINE, appear=0, star=-1))

# ---------------------------------------------------------------- pieces + atlas
atlas = np.zeros((ZH, 256), np.uint8)   # bytes
used = 0
index = {}
objects = []   # (zone, col, width, pal, hpos, appear, star)
def pack_bytes(rows):  # rows: ZH x (4*w) 2-bit -> ZH x w bytes
    h, wp = rows.shape
    out = np.zeros((h, wp // 4), np.uint8)
    for b in range(wp // 4):
        for p in range(4):
            out[:, b] |= rows[:, b * 4 + p] << (6 - 2 * p)
    return out
for e in elements:
    img = e['img']
    for z in range(NZ):
        band = img[z * ZH:(z + 1) * ZH]
        if not band.any(): continue
        if e['star'] == -1 and e['pal'] == PAL_LINE and e['appear'] == 0:
            # dust: one object per dot byte (keeps DMA cheap, objects tiny)
            xs = sorted(set(np.nonzero(band)[1] // 4))
            groups = [[x] for x in xs]
        else:
            nz = np.nonzero(band)[1]
            groups = [list(range(nz.min() // 4, nz.max() // 4 + 1))]
        for gx in groups:
            b0, b1 = gx[0], gx[-1] + 1
            data = pack_bytes(band[:, b0 * 4:b1 * 4])
            key = data.tobytes()
            if key not in index:
                wdt = b1 - b0
                assert used + wdt <= 256, 'atlas full'
                atlas[:, used:used + wdt] = data
                index[key] = used; used += wdt
            objects.append((z, index[key], b1 - b0, e['pal'], b0 * 4, e['appear'], e['star']))
objects.sort(key=lambda o: (o[0], o[5]))
per_zone = [sum(1 for o in objects if o[0] == z) for z in range(NZ)]
print('objects', len(objects), 'atlas columns', used, 'max objects/zone', max(per_zone))

# preview
pv = np.zeros((H, W, 3), np.uint8)
pal_rgb = {PAL_STAR: [(0, 0, 0), (200, 110, 40), (240, 200, 90), (255, 255, 255)],
           PAL_LINE: [(0, 0, 0), (140, 110, 20), (110, 110, 110), (190, 190, 190)],
           PAL_WORD: [(0, 0, 0), (120, 80, 20), (220, 170, 70), (250, 225, 150)],
           PAL_URL: [(0, 0, 0), (60, 90, 180), (90, 130, 220), (120, 170, 250)]}
for (z, col, wdt, pal, hpos, ap, st) in objects:
    for r in range(ZH):
        for b in range(wdt):
            v = atlas[r, col + b]
            for p in range(4):
                c = (v >> (6 - 2 * p)) & 3
                if c: pv[z * ZH + r, hpos + b * 4 + p] = pal_rgb[pal][c]
Image.fromarray(pv).resize((W * 4, H * 2 * 1), Image.NEAREST).resize((640, 480), Image.NEAREST).save(os.path.join(PREV, 'screen.png'))

# ---------------------------------------------------------------- emit WLA-DX source
L = ['; Generated by gen7800.py - do not edit.', '']
L.append('.DEFINE NUM_ZONES %d' % NZ)
L.append('.DEFINE NUM_OBJECTS %d' % len(objects))
L.append('.DEFINE MAX_PER_ZONE %d' % max(per_zone))
for r in range(ZH):
    page = 7 - r
    L.append('.ORGA $F%X00' % page)
    L.append('.SECTION "atlas%d" FORCE' % page)
    row = list(atlas[r, :used])
    for i in range(0, len(row), 16):
        L.append('.DB ' + ','.join('$%02X' % v for v in row[i:i + 16]))
    L.append('.ENDS')
L.append('.SECTION "objects" FREE')
L.append('; zone, atlas column, palette<<5 | (-width & 31), hpos, appear/2, star (+1, 0 = none)')
L.append('Objects:')
for (z, col, wdt, pal, hpos, ap, st) in objects:
    L.append('.DB %d,$%02X,$%02X,%d,%d,%d' % (z, col, (pal << 5) | ((-wdt) & 31), hpos, (ap + 1) // 2, st + 1))
L.append('.DB $FF')
L.append('.ENDS')
open(os.path.join(HERE, 'gfx.inc'), 'w').write('\n'.join(L) + '\n')
