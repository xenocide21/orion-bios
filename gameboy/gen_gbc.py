#!/usr/bin/env python3
"""Generate the Orion Game Boy Color boot-screen data (WLA-GB source: gbc_data.inc).

Same screen as the Master System BIOS, redrawn for 160x144:
  * background palette 0: 0 = night sky, 1 = constellation lines, 2/3 = dust
  * background palette 1: ORION wordmark (3 shades of gold)
  * background palette 2: orion.frjoga.com (blue)
  * object palettes 0-6: one per star, so each star fades in on its own
Everything that "appears" does so by palette fades, except the lines, which
are drawn tile by tile.
"""
import os, math
import numpy as np
from PIL import Image, ImageDraw, ImageFont

HERE = os.path.dirname(os.path.abspath(__file__))
PREV = os.path.join(HERE, 'preview'); os.makedirs(PREV, exist_ok=True)
FONT = '/usr/share/fonts/truetype/google-fonts/ofl/montserrat/Montserrat[wght].ttf'
W, H = 160, 144

STARS = [(9, 6), (31, 8), (31, 33), (11, 34), (16, 20), (20, 19.4), (24, 18.8)]
BIG = [1, 1, 1, 1, 0, 0, 0]
LINES = [(0, 4), (1, 6), (4, 3), (6, 2)]
S, CX, CY = 2.1, 80, 45
def pos(i):
    mx, my = STARS[i]
    return CX + (mx - 20) * S, CY + (my - 20) * S

# Timeline (frames). Must match the .DEFINEs the .s file reads from here.
STAR_FRAMES = [20, 32, 44, 56, 70, 76, 82]
LINE_START = 92
HIT = 150
URL_AT = HIT + 22
DONE = 228

# ---------------------------------------------------------------- tiles
groups = []                       # (mode, [tile bytes]) ; mode 0 = 2bpp, else 1bpp colour
tile_ids = {}
next_id = [1]                     # tile 0 = blank
def tile2(px):                    # 8x8 indices 0-3 -> 16 bytes
    out = bytearray()
    for r in range(8):
        out.append(sum((px[r][c] & 1) << (7 - c) for c in range(8)))
        out.append(sum(((px[r][c] >> 1) & 1) << (7 - c) for c in range(8)))
    return bytes(out)
cur = {}
def add(px, mode):
    """mode 0: 2bpp tile. mode 1-3: one-colour tile stored as 1bpp."""
    key = (mode, tile2(px))
    if not any(any(r) for r in px):
        return 0
    if key in tile_ids:
        return tile_ids[key]
    if not groups or groups[-1][0] != mode:
        groups.append((mode, []))
    if mode == 0:
        groups[-1][1].append(tile2(px))
    else:
        groups[-1][1].append(bytes(sum((1 if px[r][c] else 0) << (7 - c) for c in range(8)) for r in range(8)))
    tile_ids[key] = next_id[0]; next_id[0] += 1
    return tile_ids[key]

# ---- star sprites: one quadrant of the big star (flipped by hardware) + small star
def glow(size, rc, rh):
    c = (size - 1) / 2; a = np.zeros((size, size), int)
    for y in range(size):
        for x in range(size):
            dx, dy = x - c, y - c; r = math.hypot(dx, dy)
            v = math.exp(-(r / rc) ** 2) + 0.55 * math.exp(-(r / rh) ** 2)
            v += 0.7 * (math.exp(-(dy / 0.6) ** 2) + math.exp(-(dx / 0.6) ** 2)) * math.exp(-(r / (size * 0.42)) ** 2)
            a[y, x] = 3 if v > 0.9 else 2 if v > 0.45 else 1 if v > 0.18 else 0
    return a
big = glow(15, 1.4, 3.4)                 # centre pixel (7,7)
quad = np.zeros((8, 8), int); quad[0:8, 0:8] = big[0:8, 0:8]   # top-left incl. centre row/col
# 16x16 assembled from 4 flipped quads overlaps the centre row/column, so
# build the quad from the 15x15 star as columns/rows 0..7 and let the flipped
# copies start one pixel further (x+7 rather than x+8) - done in OAM.
small = glow(7, 0.9, 2.0)
small8 = np.zeros((8, 8), int); small8[0:7, 0:7] = small
T_QUAD = add(quad.tolist(), 0)
T_SMALL = add(small8.tolist(), 0)

# ---- text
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

runs = []                                  # (map offset, palette, [tiles])
busy = set()
def place(arr, x0, y0, mapper, mode, palno):
    h, w = arr.shape
    bigc = np.zeros((H + 16, W + 16), np.float32); bigc[y0:y0 + h, x0:x0 + w] = arr
    for ty in range(y0 // 8, (y0 + h + 7) // 8):
        row = []
        for tx in range(x0 // 8, (x0 + w + 7) // 8):
            px = mapper(bigc[ty * 8:ty * 8 + 8, tx * 8:tx * 8 + 8])
            row.append(add(px.tolist(), mode))
            busy.add((tx, ty))
        runs.append((ty * 32 + x0 // 8, palno, row))

title = render('ORION', 18, 640, 5)
TY = 88
place(title, (W - title.shape[1]) // 2, TY,
      lambda c: np.where(c < 0.2, 0, 1 + np.digitize(c, [0.45, 0.75])).astype(int), 0, 1)
url = render('orion.frjoga.com', 10, 560, 0.4, ss=6)
UY = 112
place(url, (W - url.shape[1]) // 2, UY, lambda c: np.where(c >= 0.42, 3, 0).astype(int), 3, 2)
print('title', title.shape, 'url', url.shape)

# ---- lines, revealed cell by cell
def raster(x0, y0, x1, y1):
    n = int(max(abs(x1 - x0), abs(y1 - y0))) + 1
    return [(int(round(x0 + (x1 - x0) * k / n)), int(round(y0 + (y1 - y0) * k / n)), k / n) for k in range(n + 1)]
linepx = {}
for li, (a, b) in enumerate(LINES):
    (x0, y0), (x1, y1) = pos(a), pos(b)
    # stop short of the stars so the lines run star-edge to star-edge
    dx, dy = x1 - x0, y1 - y0; L = math.hypot(dx, dy)
    ra, rb = (6 if BIG[a] else 3), (6 if BIG[b] else 3)
    x0, y0, x1, y1 = x0 + dx * ra / L, y0 + dy * ra / L, x1 - dx * rb / L, y1 - dy * rb / L
    d = {}
    for x, y, t in raster(x0, y0, x1, y1):
        c = d.setdefault((x // 8, y // 8), {'px': set(), 't': t})
        c['px'].add((x % 8, y % 8)); c['t'] = min(c['t'], t)
    linepx[li] = d
REVEAL = [0, 0, 14, 14]
events = sorted((REVEAL[li] + int(info['t'] * 14), li, cell) for li in range(4) for cell, info in linepx[li].items())
cells = {}
reveal = []
for fr, li, cell in events:
    s = cells.setdefault(cell, set()); s.add(li)
    px = [[0] * 8 for _ in range(8)]
    for l in s:
        for (x, y) in linepx[l].get(cell, {'px': set()})['px']:
            px[y][x] = 1
    reveal.append((LINE_START + fr, cell[1] * 32 + cell[0], add(px, 1)))
    busy.add(cell)

# ---- dust tiles: the code scatters them over empty map cells
DUST = []
for k, (x, y, c) in enumerate([(3, 4, 2), (2, 6, 2), (5, 2, 3), (6, 5, 3)]):
    px = [[0] * 8 for _ in range(8)]; px[y][x] = c
    DUST.append(add(px, c))
assert DUST == list(range(DUST[0], DUST[0] + 4))
print('tiles', next_id[0] - 1, 'groups', [(m, len(t)) for m, t in groups])

# ---------------------------------------------------------------- palettes
def rgb(r, g, b): return (r >> 3) | ((g >> 3) << 5) | ((b >> 3) << 10)
SKY = rgb(0, 0, 0)
# entity numbers used by the code (levels: 0 black, 8 full colour, 16 white)
E_SKY, E_LINES, E_DUST, E_TWINK, E_WORD, E_URL, E_STAR0 = range(7)
PALS = [   # (colour, entity) x 4
    [(SKY, E_SKY), (rgb(170, 85, 20), E_LINES), (rgb(90, 90, 110), E_DUST), (rgb(190, 190, 210), E_TWINK)],
    [(SKY, E_SKY), (rgb(170, 85, 0), E_WORD), (rgb(255, 170, 0), E_WORD), (rgb(255, 255, 90), E_WORD)],
    [(SKY, E_SKY), (SKY, E_SKY), (SKY, E_SKY), (rgb(90, 170, 255), E_URL)],
] + [[(0, E_STAR0 + i), (rgb(255, 85, 0), E_STAR0 + i), (rgb(255, 170, 85), E_STAR0 + i), (rgb(255, 255, 255), E_STAR0 + i)] for i in range(7)]
NUM_BG_PALS = 3

# ---------------------------------------------------------------- audio
# register writes: (frame, register low byte, value)
aw = []
def R(f, reg, v): aw.append((f, reg, v & 0xFF))
def sq(hz): return 2048 - round(131072 / hz)
def wv(hz): return 2048 - round(65536 / hz)
def note(f, ch, hz, env=None):
    base = {1: 0x10, 2: 0x15}[ch]
    x = sq(hz)
    if env is not None: R(f, base + 2, env)
    R(f, base + 3, x & 0xFF); R(f, base + 4, 0x80 | (x >> 8))
NOTES = [587.3, 740.0, 880.0, 1174.7, 1318.5, 1480.0, 1760.0]
for k, (f, hz) in enumerate(zip(STAR_FRAMES, NOTES)):
    note(f, 1, hz, 0xC3 if k == 0 else None)
    note(f + 3, 2, hz * 2, 0x43 if k == 0 else None)
# swell: ch1 rising sweep + noise fading in
SW = 112
R(SW, 0x10, 0x56)                     # sweep up, period 5, shift 6
note(SW, 1, 220, 0x0D)                # volume rises from 0
R(SW, 0x21, 0x0C)                     # noise: volume rises from 0
R(SW, 0x22, 0x57); R(SW, 0x23, 0x80)
for f, v in zip(range(SW + 6, HIT, 6), [0x56, 0x55, 0x47, 0x46, 0x45, 0x37]):
    R(f, 0x22, v)                     # noise pitch climbs
# hit
R(HIT, 0x10, 0x00)
note(HIT, 1, 587.3, 0xF2)             # D5
note(HIT, 2, 880.0, 0xE3)             # A5
R(HIT, 0x21, 0xF4); R(HIT, 0x22, 0x31); R(HIT, 0x23, 0x80)   # crash
R(HIT, 0x1A, 0x80); R(HIT, 0x1C, 0x20)                         # boom on the wave channel
x = wv(55); R(HIT, 0x1D, x & 0xFF); R(HIT, 0x1E, 0x80 | (x >> 8))
R(HIT + 10, 0x1C, 0x40); R(HIT + 22, 0x1C, 0x60); R(HIT + 40, 0x1C, 0x00)
for k, hz in enumerate([1174.7, 1480.0, 1760.0, 2349.3, 2793.8]):
    note(URL_AT - 2 + k * 5, 2, hz, 0x92 if k == 0 else None)
aw.sort(key=lambda e: e[0])
assert all(f < 256 for f, _, _ in aw)
WAVE = [0x01, 0x23, 0x45, 0x67, 0x89, 0xAB, 0xCD, 0xEF, 0xFE, 0xDC, 0xBA, 0x98, 0x76, 0x54, 0x32, 0x10]

# ---------------------------------------------------------------- OAM
oam = []
for i in range(7):
    x, y = pos(i); x, y = int(round(x)), int(round(y))
    if BIG[i]:   # 15x15: quads at offsets (0,0) (7,0) (0,7) (7,7), flipped
        for qx, qy, fl in [(0, 0, 0x00), (7, 0, 0x20), (0, 7, 0x40), (7, 7, 0x60)]:
            oam.append((y - 7 + qy + 16, x - 7 + qx + 8, T_QUAD, fl | i))
    else:
        oam.append((y - 3 + 16, x - 3 + 8, T_SMALL, i))
print('sprites', len(oam))

# ---------------------------------------------------------------- preview
def col(c):
    return ((c & 31) * 255 // 31, ((c >> 5) & 31) * 255 // 31, ((c >> 10) & 31) * 255 // 31)
tiles_flat = {}
for (mode, data), tid in tile_ids.items():
    tiles_flat[tid] = data
pv = np.zeros((H, W, 3), np.uint8); pv[:, :] = col(SKY)
def blit_tile(tid, tx, ty, pal):
    d = tiles_flat[tid]
    for r in range(8):
        for c in range(8):
            v = ((d[r * 2] >> (7 - c)) & 1) | (((d[r * 2 + 1] >> (7 - c)) & 1) << 1)
            if v and 0 <= ty * 8 + r < H and 0 <= tx * 8 + c < W:
                pv[ty * 8 + r, tx * 8 + c] = col(PALS[pal][v][0])
for off, pal, row in runs:
    for i, t in enumerate(row):
        if t: blit_tile(t, off % 32 + i, off // 32, pal)
for fr, off, t in reveal: blit_tile(t, off % 32, off // 32, 0)
for (y, x, t, a) in oam:
    d = tiles_flat[t]
    for r in range(8):
        for c in range(8):
            rr = 7 - r if a & 0x40 else r; cc = 7 - c if a & 0x20 else c
            v = ((d[rr * 2] >> (7 - cc)) & 1) | (((d[rr * 2 + 1] >> (7 - cc)) & 1) << 1)
            if v: pv[y - 16 + r, x - 8 + c] = col(PALS[NUM_BG_PALS + (a & 7)][v][0])
Image.fromarray(pv).resize((W * 4, H * 4), Image.NEAREST).save(os.path.join(PREV, 'gbc_screen.png'))

# ---------------------------------------------------------------- emit
def db(vals):
    vals = list(vals)
    return '\n'.join('.DB ' + ','.join('$%02X' % v for v in vals[i:i + 16]) for i in range(0, len(vals), 16))
L = ['; Generated by gen_gbc.py - do not edit.']
for k, v in [('STAR_FRAMES', None), ('LINE_START', LINE_START), ('HIT', HIT), ('URL_AT', URL_AT), ('DONE', DONE),
             ('DUST_TILE', DUST[0]), ('NUM_SPRITES', len(oam)), ('NUM_PALS', len(PALS))]:
    if v is not None: L.append('.DEFINE %s %d' % (k, v))
for i, f in enumerate(STAR_FRAMES): L.append('.DEFINE STAR%d %d' % (i, f))
def section(name, comment, vals):
    L.append('.SECTION "%s" FREE' % name); L.append('%s: ; %s' % (name, comment)); L.append(db(vals)); L.append('.ENDS')
td = []
for mode, ts in groups:
    td += [len(ts), mode]
    for t in ts:
        rows = [t[i * 2:i * 2 + 2] for i in range(8)] if mode == 0 else [t[i:i + 1] for i in range(8)]
        td.append(sum(0x80 >> i for i, r in enumerate(rows) if any(r)))
        for r in rows:
            if any(r): td += list(r)
td += [0]
section('TileGroups', 'count, mode (0 = 2bpp, 1-3 = 1bpp in that colour); per tile a row mask then the non-empty rows; 0 = end', td)
def runbytes(sel):
    rs = []
    for off, pal, row in runs:
        if not sel(pal): continue
        while row and row[0] == 0: off += 1; row = row[1:]
        while row and row[-1] == 0: row = row[:-1]
        if row: rs += [off & 0xFF, (off >> 8) | (pal << 4), len(row)] + row
    return rs + [0xFF]
rs = runbytes(lambda p: p != 2)
section('MapRuns', 'offset lo, offset hi | palette << 4, count, tiles; $FF = end', rs)
ur = runbytes(lambda p: p == 2)
section('UrlRuns', 'the URL, written when it appears', ur)
rs = rs + ur
rv = []
for fr, off, t in reveal: rv += [fr, off & 0xFF, off >> 8, t]
rv += [0xFF]
section('Reveal', 'frame, map offset lo, hi, tile; $FF = end', rv)
section('OamData', 'y, x, tile, attributes', [b for o in oam for b in o])
pd = []
for p in PALS[:NUM_BG_PALS]:
    for c, e in p: pd += [c & 0xFF, c >> 8, e]
section('BgPalData', 'colour lo, hi, entity (x4 per background palette)', pd)
sc = []
for c, e in PALS[NUM_BG_PALS]: sc += [c & 0xFF, c >> 8]
section('StarCols', 'star palette colours; star i uses entity E_STAR0 + i', sc)
section('WaveData', 'wave channel pattern', WAVE)
ad = []
for f, r, v in aw: ad += [f, r, v]
ad += [0xFF]
section('AudioWrites', 'frame, $FFxx register, value; $FF = end', ad)
L.append('.DEFINE E_STAR0 %d' % E_STAR0)
L.append('.DEFINE NUM_BG_PALS %d' % NUM_BG_PALS)
open(os.path.join(HERE, 'gbc_data.inc'), 'w').write('\n'.join(L) + '\n')
size = len(td) + len(rs) + len(rv) + len(oam) * 4 + len(pd) + len(sc) + 16 + len(ad)
print('data bytes', size, '(tiles %d runs %d reveal %d oam %d pal %d audio %d)' % (len(td), len(rs), len(rv), len(oam) * 4, len(pd), len(ad)))
