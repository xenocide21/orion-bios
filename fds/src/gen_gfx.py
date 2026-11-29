#!/usr/bin/env python3
"""Generate the Orion FDS boot-screen graphics as asm6f data (gfx.asm).

- Constellation geometry from the orion.frjoga.com mark (orion-mark.svg, 40x40 viewBox).
- Lines become 1bpp background tiles, revealed tile-by-tile along each line.
- Stars are sprites (16x16 from one mirrored quadrant tile, 8x8 for the belt).
- ORION wordmark: Montserrat SemiBold rendered to 2bpp tiles; URL: 1bpp tiles.
Writes gfx.asm and preview/screen.png.
"""
import os, math, random
import numpy as np
from PIL import Image, ImageDraw, ImageFont

HERE = os.path.dirname(os.path.abspath(__file__))
PREV = os.path.join(HERE, 'preview'); os.makedirs(PREV, exist_ok=True)
FONT = '/usr/share/fonts/truetype/google-fonts/ofl/montserrat/Montserrat[wght].ttf'

W, H = 256, 240
FIRST_TILE = 0x40          # font occupies $00-$28
NT = 0x2000

# ---------------------------------------------------------------- geometry
STARS = [  # mark x, y, radius ; order of appearance (Betelgeuse, Bellatrix, Rigel, Saiph, belt)
    (9, 6, 2.4), (31, 8, 2.2), (31, 33, 2.6), (11, 34, 2.2),
    (16, 20, 1.8), (20, 19.4, 1.8), (24, 18.8, 1.8)]
LINES = [(0, 4), (1, 6), (4, 3), (6, 2)]
S, CX, CY = 3.4, 128, 84
def pos(i):
    mx, my, _ = STARS[i]
    return CX + (mx - 20) * S, CY + (my - 20) * S

# ---------------------------------------------------------------- tile pool
class Pool:
    def __init__(self):
        self.tiles = []   # (kind, bytes)
        self.index = {}
    def add(self, kind, data):
        key = (kind, bytes(data))
        if key not in self.index:
            self.index[key] = FIRST_TILE + len(self.tiles)
            self.tiles.append(key)
        return self.index[key]

pool = Pool()

def tile_1bpp(px):  # px: 8x8 bool
    return [int(''.join('1' if px[r][c] else '0' for c in range(8)), 2) for r in range(8)]

def tile_2bpp(px):  # px: 8x8 ints 0..3 -> 16 bytes (plane0 then plane1)
    p0 = [int(''.join(str(px[r][c] & 1) for c in range(8)), 2) for r in range(8)]
    p1 = [int(''.join(str((px[r][c] >> 1) & 1) for c in range(8)), 2) for r in range(8)]
    return p0 + p1

# ---------------------------------------------------------------- lines -> reveal list
def raster_line(x0, y0, x1, y1):
    pts = []
    n = int(max(abs(x1 - x0), abs(y1 - y0))) + 1
    for k in range(n + 1):
        t = k / n
        pts.append((int(round(x0 + (x1 - x0) * t)), int(round(y0 + (y1 - y0) * t)), t))
    return pts

cell_lines = {}   # (tx, ty) -> set of line idx currently revealed
line_pixels = {}  # line idx -> {(tx,ty): set of (px,py)}
for li, (a, b) in enumerate(LINES):
    x0, y0 = pos(a); x1, y1 = pos(b)
    cells = {}
    for (x, y, t) in raster_line(x0, y0, x1, y1):
        cells.setdefault((x // 8, y // 8), {'px': set(), 't': t})
        cells[(x // 8, y // 8)]['px'].add((x % 8, y % 8))
        cells[(x // 8, y // 8)]['t'] = min(cells[(x // 8, y // 8)]['t'], t)
    line_pixels[li] = cells

REVEAL_START = [0, 0, 18, 18]   # frames after the lines begin (lines 0,1 then 2,3)
REVEAL_LEN = 18
events = []
for li in range(4):
    for cell, info in line_pixels[li].items():
        events.append((REVEAL_START[li] + int(info['t'] * (REVEAL_LEN - 1)), li, cell))
events.sort()
reveal = []
canvas_lines = Image.new('L', (W, H), 0)
for fr, li, cell in events:
    s = cell_lines.setdefault(cell, set()); s.add(li)
    px = [[False] * 8 for _ in range(8)]
    for l in s:
        for (x, y) in line_pixels[l].get(cell, {'px': set()})['px']:
            px[y][x] = True
    t = pool.add('lo', tile_1bpp(px))
    addr = NT + cell[1] * 32 + cell[0]
    reveal.append((fr, addr, t))

# ---------------------------------------------------------------- text rendering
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
    bb = img.getbbox(); img = img.crop(bb)
    img = img.resize(((img.width + ss - 1) // ss, (img.height + ss - 1) // ss), Image.LANCZOS)
    return np.asarray(img, np.float32) / 255

def place_block(arr, levels, x0, y0, kind):
    """arr: float image; returns runs [(addr, [tiles])] for the covering tile rectangle."""
    h, w = arr.shape
    tx0, ty0 = x0 // 8, y0 // 8
    tx1, ty1 = (x0 + w + 7) // 8, (y0 + h + 7) // 8
    big = np.zeros((H, W), np.float32)
    big[y0:y0 + h, x0:x0 + w] = arr
    runs = []
    for ty in range(ty0, ty1):
        row = []
        for tx in range(tx0, tx1):
            cell = big[ty * 8:ty * 8 + 8, tx * 8:tx * 8 + 8]
            if kind == '2bpp':
                q = np.digitize(cell, levels)  # 0..3
                tid = pool.add('2bpp', tile_2bpp(q.tolist())) if q.any() else 0x24
            else:
                b = cell >= levels
                tid = pool.add('both', tile_1bpp(b.tolist())) if b.any() else 0x24
            row.append(tid)
        runs.append((NT + ty * 32 + tx0, row))
    return runs, big

title = render('ORION', 26, 620, 7)
TITLE_Y = 154
tx = (W - title.shape[1]) // 2
title_runs, title_big = place_block(title, [0.18, 0.45, 0.75], tx, TITLE_Y, '2bpp')

url = render('orion.frjoga.com', 10, 560, 0.6, ss=6)
URL_Y = 190
ux = (W - url.shape[1]) // 2
url_runs, url_big = place_block(url, 0.42, ux, URL_Y, '1bpp')

# ---------------------------------------------------------------- dust (background twinkle)
rng = random.Random(0x0b0d1a)
dust_tiles = []
for k in range(6):
    px = [[False] * 8 for _ in range(8)]
    px[rng.randrange(1, 7)][rng.randrange(1, 7)] = True
    dust_tiles.append(px)
busy = set(cell_lines.keys())
for addr, row in title_runs + url_runs:
    for i in range(len(row)):
        a = addr + i - NT; busy.add((a % 32, a // 32))
for i in range(7):
    x, y = pos(i); busy |= {((int(x) // 8) + dx, (int(y) // 8) + dy) for dx in (-1, 0, 1) for dy in (-1, 0, 1)}
dust_runs = []
dust_cells = []
while len(dust_cells) < 44:
    cx, cy = rng.randrange(1, 31), rng.randrange(3, 28)
    if (cx, cy) in busy or any(abs(cx - a) + abs(cy - b) < 3 for a, b in dust_cells): continue
    dust_cells.append((cx, cy))
for (cx, cy) in dust_cells:
    # half the dust uses colour 2, half colour 3 -> they twinkle out of phase
    px = dust_tiles[rng.randrange(len(dust_tiles))]
    kind = 'hi' if rng.random() < 0.5 else 'both'
    dust_runs.append((NT + cy * 32 + cx, [pool.add(kind, tile_1bpp(px))]))

# ---------------------------------------------------------------- attributes
# palettes: 0 = lines/dust, 1 = wordmark, 2 = url, 3 = messages (rows 26-27)
attr = [0] * 64
def set_pal(ty, pal):
    for tx in range(0, 32, 2):
        i = (ty // 4) * 8 + tx // 4
        shift = ((ty % 4) // 2) * 4 + ((tx % 4) // 2) * 2
        attr[i] = (attr[i] & ~(3 << shift)) | (pal << shift)
for addr, row in title_runs:
    ty = (addr - NT) // 32; set_pal(ty, 1)
for addr, row in url_runs:
    ty = (addr - NT) // 32; set_pal(ty, 2)
set_pal(26, 3); set_pal(27, 3)

# ---------------------------------------------------------------- sprite tiles
def glow(size, cx, cy, r_core, r_halo, spikes):
    a = np.zeros((size, size))
    for y in range(size):
        for x in range(size):
            dx, dy = x + 0.5 - cx, y + 0.5 - cy
            r = math.hypot(dx, dy)
            v = math.exp(-(r / r_core) ** 2) + 0.55 * math.exp(-(r / r_halo) ** 2)
            if spikes:
                v += 0.7 * (math.exp(-(dy / 0.6) ** 2) + math.exp(-(dx / 0.6) ** 2)) * math.exp(-(r / 6.5) ** 2)
            a[y, x] = v
    return np.digitize(a, [0.18, 0.45, 0.9])
big = glow(16, 8, 8, 1.7, 4.2, True)
quad = big[0:8, 0:8]             # top-left quadrant; others are mirrors
small = glow(8, 4, 4, 1.1, 2.4, True)
spr_big = tile_2bpp(quad.tolist())
spr_small = tile_2bpp(small.tolist())

# ---------------------------------------------------------------- preview
pal_rgb = {'bg': (8, 8, 12)}
prev = np.zeros((H, W, 3), np.uint8); prev[:] = (8, 8, 16)
NESC = {'line': (136, 112, 0), 'title': [(0, 0, 0), (120, 60, 0), (252, 160, 68), (248, 216, 120)],
        'url': (120, 180, 248), 'dust': (188, 188, 188), 'star': [(0, 0, 0), (252, 160, 68), (248, 216, 120), (255, 255, 255)]}
for fr, addr, t in reveal:
    a = addr - NT; tx, ty = a % 32, a // 32
    kind, data = pool.tiles[t - FIRST_TILE]
    for r in range(8):
        for c in range(8):
            if data[r] >> (7 - c) & 1: prev[ty * 8 + r, tx * 8 + c] = NESC['line']
def blit_runs(runs, color_fn):
    for addr, row in runs:
        for i, t in enumerate(row):
            if t == 0x24: continue
            a = addr + i - NT; tx, ty = a % 32, a // 32
            kind, data = pool.tiles[t - FIRST_TILE]
            for r in range(8):
                for c in range(8):
                    if kind == '2bpp':
                        v = (data[r] >> (7 - c) & 1) | ((data[r + 8] >> (7 - c) & 1) << 1)
                    else:
                        v = data[r] >> (7 - c) & 1
                    if v: prev[ty * 8 + r, tx * 8 + c] = color_fn(v)
blit_runs(title_runs, lambda v: NESC['title'][v])
blit_runs(url_runs, lambda v: NESC['url'])
blit_runs(dust_runs, lambda v: NESC['dust'])
for i in range(7):
    x, y = pos(i); x, y = int(round(x)), int(round(y))
    if i < 4:
        for qy in range(16):
            for qx in range(16):
                v = big[qy, qx]
                if v: prev[y - 8 + qy, x - 8 + qx] = NESC['star'][v]
    else:
        for qy in range(8):
            for qx in range(8):
                v = small[qy, qx]
                if v: prev[y - 4 + qy, x - 4 + qx] = NESC['star'][v]
Image.fromarray(prev).resize((W * 3, H * 3), Image.NEAREST).save(os.path.join(PREV, 'screen.png'))

# ---------------------------------------------------------------- emit asm
def db(vals):
    out = []
    for i in range(0, len(vals), 16):
        out.append('    DB ' + ','.join('$%02X' % v for v in vals[i:i + 16]))
    return '\n'.join(out)

L = ['; Generated by gen_gfx.py - do not edit.', '']
L.append('GFX_TILE_COUNT EQU %d' % len(pool.tiles))
L.append('GFX_FIRST_TILE EQU $%02X' % FIRST_TILE)
# tiles: a stream of [kind, 8 or 16 bytes]; kinds: 0=lo plane, 1=hi plane, 2=both planes, 3=2bpp
kmap = {'lo': 0, 'hi': 1, 'both': 2, '2bpp': 3}
stream = []
for kind, data in pool.tiles:
    stream.append(kmap[kind]); stream += list(data)
L.append('GfxTiles:'); L.append(db(stream))
runs = title_runs + url_runs + dust_runs
rs = []
for addr, row in runs:
    while row and row[0] == 0x24: addr += 1; row = row[1:]
    while row and row[-1] == 0x24: row = row[:-1]
    if not row: continue
    rs += [addr >> 8, addr & 0xFF, len(row)] + row
rs += [0x23, 0xC0, 64] + attr
rs += [0]
L2 = ['; Generated by gen_gfx.py - do not edit.', 'GfxRuns:', db(rs)]
L2.append('GfxReveal:  ; frame, addr hi, addr lo, tile')
rv = []
for fr, addr, t in reveal: rv += [fr, addr >> 8, addr & 0xFF, t]
rv += [0xFF]
L2.append(db(rv))
open(os.path.join(HERE, 'gfx_lists.asm'), 'w').write('\n'.join(L2) + '\n')
L.append('GfxStars:   ; x, y (centre), big?')
st = []
for i in range(7):
    x, y = pos(i); st += [int(round(x)), int(round(y)), 1 if i < 4 else 0]
L.append(db(st))
L.append('GfxSprBig:'); L.append(db(spr_big))
L.append('GfxSprSmall:'); L.append(db(spr_small))
open(os.path.join(HERE, 'gfx.asm'), 'w').write('\n'.join(L) + '\n')
total = len(stream) + len(rs) + len(rv) + len(st) + 32
print('tiles', len(pool.tiles), 'kinds', {k: sum(1 for t in pool.tiles if t[0] == k) for k in kmap},
      'reveal', len(reveal), 'data bytes', total)
print('title', title.shape, 'url', url.shape)
