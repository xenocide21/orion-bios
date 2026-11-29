#!/usr/bin/env python3
"""Generate the Orion GBA boot-screen data (C header: orion_data.h).

Mode 4 bitmap (240x160, 8 bits per pixel). Palette layout used by the code:
    0        night sky
    1-15     constellation lines (anti-aliasing alpha 1..15)
    17-31    ORION wordmark (alpha 1..15)
    33-47    orion.frjoga.com (alpha 1..15)
    48-51    dust
    64+16i+a star i, glow intensity a (1..15)
    192-207  wordmark shine (alpha 1..15)
Audio is a small software synth (see orion_boot.c); this file supplies the
note table, the event list and a sine table.
"""
import os, math
import numpy as np
from PIL import Image, ImageDraw, ImageFont

HERE = os.path.dirname(os.path.abspath(__file__))
PREV = os.path.join(HERE, 'preview'); os.makedirs(PREV, exist_ok=True)
FONT = '/usr/share/fonts/truetype/google-fonts/ofl/montserrat/Montserrat[wght].ttf'
W, H = 240, 160
RATE = 18157                       # 280896 cycles per frame / 924 = 304 samples per frame

STARS = [(9, 6), (31, 8), (31, 33), (11, 34), (16, 20), (20, 19.4), (24, 18.8)]
BIG = [1, 1, 1, 1, 0, 0, 0]
LINES = [(0, 4), (1, 6), (4, 3), (6, 2)]
S, CX, CY = 3.0, 120, 54
def pos(i):
    mx, my = STARS[i]
    return CX + (mx - 20) * S, CY + (my - 20) * S

STAR_FRAMES = [16, 28, 40, 52, 66, 72, 78]
LINE_START = 86
LINE_FRAMES = 20                   # frames to draw one line
LINE_STAGGER = [0, 0, 16, 16]
SWELL = 104
HIT = 142
URL_AT = 164
SHINE_AT = 172
DONE = 222

# ---------------------------------------------------------------- glow sprites
def glow(size, rc, rh):
    c = (size - 1) / 2; a = np.zeros((size, size), int)
    for y in range(size):
        for x in range(size):
            dx, dy = x - c, y - c; r = math.hypot(dx, dy)
            v = math.exp(-(r / rc) ** 2) + 0.5 * math.exp(-(r / rh) ** 2)
            v += 0.75 * (math.exp(-(dy / 0.55) ** 2) + math.exp(-(dx / 0.55) ** 2)) * math.exp(-(r / (size * 0.42)) ** 2)
            a[y, x] = max(0, min(15, int(round(v * 11))))
    return a
big = glow(25, 1.9, 4.6)
small = glow(13, 1.2, 2.7)

def pack4(arr):
    flat = [int(v) for v in arr.flatten()]
    if len(flat) & 1: flat.append(0)
    return [flat[i] | (flat[i + 1] << 4) for i in range(0, len(flat), 2)]

# ---------------------------------------------------------------- text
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
    a = np.asarray(img.resize(((img.width + ss - 1) // ss, (img.height + ss - 1) // ss), Image.LANCZOS), np.float32) / 255
    q = np.clip(np.round(a * 15), 0, 15).astype(int)
    q[q < 2] = 0
    return q
title = render('ORION', 28, 640, 9)
TY = 106
url = render('orion.frjoga.com', 12, 560, 0.6)
UY = 136
TX = (W - title.shape[1]) // 2
UX = (W - url.shape[1]) // 2
print('title', title.shape, 'url', url.shape)

def rle(arr):
    """Bytes: n | 0x80 = n zero pixels (1..127) ; n (1..127) = n literal pixels, 4bpp packed follow."""
    flat = [int(v) for v in arr.flatten()]
    out = []; i = 0
    while i < len(flat):
        if flat[i] == 0:
            j = i
            while j < len(flat) and flat[j] == 0 and j - i < 127: j += 1
            out.append(0x80 | (j - i)); i = j
        else:
            j = i
            while j < len(flat) and flat[j] != 0 and j - i < 127: j += 1
            lit = flat[i:j]
            out.append(j - i)
            if len(lit) & 1: lit = lit + [0]
            out += [lit[k] | (lit[k + 1] << 4) for k in range(0, len(lit), 2)]
            i = j
    return out + [0]
title_rle, url_rle = rle(title), rle(url)

# ---------------------------------------------------------------- lines (16.16 fixed point, one step per major-axis pixel)
lines = []
for li, (a, b) in enumerate(LINES):
    (x0, y0), (x1, y1) = pos(a), pos(b)
    dx, dy = x1 - x0, y1 - y0; L = math.hypot(dx, dy)
    ra, rb = (9 if BIG[a] else 5), (9 if BIG[b] else 5)
    x0, y0, x1, y1 = x0 + dx * ra / L, y0 + dy * ra / L, x1 - dx * rb / L, y1 - dy * rb / L
    dx, dy = x1 - x0, y1 - y0
    steep = abs(dy) > abs(dx)
    n = int(round(abs(dy) if steep else abs(dx)))
    sx, sy = dx / n, dy / n
    f = lambda v: int(round(v * 65536)) & 0xFFFFFFFF
    lines.append((f(x0), f(y0), f(sx), f(sy), n, 1 if steep else 0, LINE_START + LINE_STAGGER[li]))

# ---------------------------------------------------------------- dust (positions chosen here, away from everything)
rng = np.random.default_rng(0x0b10)
occ = np.zeros((H, W), bool)
for i in range(7):
    x, y = pos(i); r = 14 if BIG[i] else 8
    occ[max(0, int(y) - r):int(y) + r, max(0, int(x) - r):int(x) + r] = True
occ[TY - 4:TY + title.shape[0] + 4, TX - 4:TX + title.shape[1] + 4] = True
occ[UY - 4:UY + url.shape[0] + 4, UX - 4:UX + url.shape[1] + 4] = True
for (x0, y0, sx, sy, n, steep, _) in lines:
    def g(v): return (v - (1 << 32) if v & 0x80000000 else v) / 65536
    for k in range(n + 1):
        x, y = int(g(x0) + g(sx) * k), int(g(y0) + g(sy) * k)
        occ[max(0, y - 4):y + 5, max(0, x - 4):x + 5] = True
dust = []
while len(dust) < 70:
    x, y = int(rng.integers(2, W - 2)), int(rng.integers(2, H - 2))
    if occ[y, x] or any(abs(x - a) + abs(y - b) < 9 for a, b, _ in dust): continue
    dust.append((x, y, int(rng.integers(0, 4))))

# ---------------------------------------------------------------- audio
def inc(hz): return int(round(hz * (1 << 32) / RATE)) & 0xFFFFFFFF
def decay(seconds):   # per 16-sample block, Q16: amplitude falls to 1/e^3 (~5%) in `seconds`
    blocks = seconds * RATE / 16
    return int(round(65536 * math.exp(-3 / blocks)))
def slide(ratio, seconds):   # per-block Q16 multiplier on the phase increment
    blocks = seconds * RATE / 16
    return int(round(65536 * ratio ** (1 / blocks)))
EV = []   # frame, kind, pan (0 left .. 64 right), amp (0..255), inc, decay, slide, attack blocks
SINE, NOISE, SWELLN = 0, 1, 2
def ev(f, kind, pan, amp, hz, dec, sl=65536, att=1):
    EV.append((f, kind, pan, amp, inc(hz) if kind == SINE else int(hz), decay(dec) if dec else 65536, sl, att))
NOTES = [587.3, 740.0, 880.0, 1174.7, 1318.5, 1480.0, 1760.0]
for i, (f, hz) in enumerate(zip(STAR_FRAMES, NOTES)):
    x, _ = pos(i); pan = int(round(8 + (x - 60) / 120 * 48)); pan = max(0, min(64, pan))
    ev(f, SINE, pan, 120, hz, 1.6)
    ev(f, SINE, pan, 30, hz * 2, 0.7)
    ev(f + 7, SINE, 64 - pan, 34, hz, 1.0)          # echo from the other side
# swell: filtered noise opening up + a rising tone, both growing
ev(SWELL, SWELLN, 32, 110, 0, 0, att=(HIT - SWELL) * 304 // 16)
ev(SWELL, SINE, 32, 70, 147, 0, slide(4.0, (HIT - SWELL) / 59.73), att=(HIT - SWELL) * 304 // 16)
# hit
ev(HIT, SINE, 32, 210, 96, 0.9, slide(0.45, 0.6))   # boom
ev(HIT, NOISE, 32, 120, 0, 0.7)                     # crash
ev(HIT, SINE, 20, 80, 587.3, 2.2)                   # D5
ev(HIT, SINE, 44, 70, 880.0, 2.2)                   # A5
ev(HIT, SINE, 32, 55, 1174.7, 1.8)                  # D6
ev(HIT, SINE, 32, 50, 293.7, 2.4)                   # D4
for k, hz in enumerate([1174.7, 1480.0, 1760.0, 2349.3, 2793.8, 3520.0]):
    ev(URL_AT - 2 + k * 4, SINE, 12 if k & 1 else 52, 60 - k * 5, hz, 0.45)
EV.sort(key=lambda e: e[0])
EV.append((0xFFFF, 0, 0, 0, 0, 0, 0, 0))
SINE_T = [int(round(127 * math.sin(2 * math.pi * k / 256))) & 0xFF for k in range(256)]

# ---------------------------------------------------------------- preview (static, everything at full brightness)
def lerp(a, b, t): return tuple(int(round(a[i] + (b[i] - a[i]) * t)) for i in range(3))
SKY = (4, 5, 14)
LINEC = (170, 90, 30)
def star_col(a):
    t = a / 15
    if t < 0.35: return lerp(SKY, (255, 70, 0), t / 0.35)
    if t < 0.7: return lerp((255, 70, 0), (255, 170, 90), (t - 0.35) / 0.35)
    return lerp((255, 170, 90), (255, 255, 255), (t - 0.7) / 0.3)
def word_col(a):
    t = a / 15
    if t < 0.5: return lerp(SKY, (190, 95, 0), t / 0.5)
    return lerp((190, 95, 0), (255, 235, 90), (t - 0.5) / 0.5)
pv = np.zeros((H, W, 3), np.uint8); pv[:, :] = SKY
for (x0, y0, sx, sy, n, steep, _) in lines:
    def g(v): return (v - (1 << 32) if v & 0x80000000 else v) / 65536
    for k in range(n + 1):
        x, y = g(x0) + g(sx) * k, g(y0) + g(sy) * k
        if steep:
            fx = x - math.floor(x); xi = int(math.floor(x))
            for xx, al in ((xi, 1 - fx), (xi + 1, fx)): pv[int(round(y)), xx] = lerp(SKY, LINEC, al)
        else:
            fy = y - math.floor(y); yi = int(math.floor(y))
            for yy, al in ((yi, 1 - fy), (yi + 1, fy)): pv[yy, int(round(x))] = lerp(SKY, LINEC, al)
for i in range(7):
    g_ = big if BIG[i] else small; s = g_.shape[0]
    x, y = pos(i); x, y = int(round(x)) - s // 2, int(round(y)) - s // 2
    for yy in range(s):
        for xx in range(s):
            if g_[yy, xx]: pv[y + yy, x + xx] = star_col(g_[yy, xx])
for yy in range(title.shape[0]):
    for xx in range(title.shape[1]):
        if title[yy, xx]: pv[TY + yy, TX + xx] = word_col(title[yy, xx])
for yy in range(url.shape[0]):
    for xx in range(url.shape[1]):
        if url[yy, xx]: pv[UY + yy, UX + xx] = lerp(SKY, (90, 170, 255), url[yy, xx] / 15)
for x, y, k in dust: pv[y, x] = [(70, 70, 90), (120, 120, 140), (190, 190, 210), (150, 150, 170)][k]
Image.fromarray(pv).resize((W * 3, H * 3), Image.NEAREST).save(os.path.join(PREV, 'gba_screen.png'))

# ---------------------------------------------------------------- emit
def arr(name, ctype, vals, per=16):
    vals = list(vals)
    body = ',\n'.join('  ' + ','.join(str(v) for v in vals[i:i + per]) for i in range(0, len(vals), per))
    return 'static const %s %s[%d] = {\n%s\n};\n' % (ctype, name, len(vals), body)
o = ['/* Generated by gen_gba.py - do not edit. */']
for k, v in [('STAR_FRAMES', None), ('LINE_FRAMES', LINE_FRAMES), ('SWELL', SWELL), ('HIT', HIT), ('URL_AT', URL_AT),
             ('SHINE_AT', SHINE_AT), ('DONE', DONE), ('TX', TX), ('TY', TY), ('TW', title.shape[1]), ('TH', title.shape[0]),
             ('UX', UX), ('UY', UY), ('UW', url.shape[1]), ('UH', url.shape[0]), ('BIG_SIZE', big.shape[0]),
             ('SMALL_SIZE', small.shape[0]), ('NUM_DUST', len(dust))]:
    if v is not None: o.append('#define %s %d' % (k, v))
o.append('#define SKY_R %d\n#define SKY_G %d\n#define SKY_B %d' % SKY)
o.append(arr('star_frames', 'u8', STAR_FRAMES))
o.append(arr('star_xy', 'u8', [int(round(c)) for i in range(7) for c in pos(i)]))
o.append(arr('glow_big', 'u8', pack4(big)))
o.append(arr('glow_small', 'u8', pack4(small)))
o.append(arr('title_rle', 'u8', title_rle))
o.append(arr('url_rle', 'u8', url_rle))
o.append('typedef struct { u32 x, y, sx, sy; u16 n, steep, start; } LineDef;')
o.append('static const LineDef line_defs[4] = {\n' + ',\n'.join('  {%uu,%uu,%uu,%uu,%d,%d,%d}' % l for l in lines) + '\n};')
o.append(arr('dust_xy', 'u8', [v for d in dust for v in d]))
o.append('typedef struct { u16 frame; u8 kind, pan, amp; u32 inc; u32 decay; u32 slide; u16 attack; } SynthEvent;')
o.append('static const SynthEvent events[%d] = {\n' % len(EV) + ',\n'.join('  {%d,%d,%d,%d,%uu,%uu,%uu,%d}' % e for e in EV) + '\n};')
o.append(arr('sine', 's8', [v - 256 if v > 127 else v for v in SINE_T]))
open(os.path.join(HERE, 'orion_data.h'), 'w').write('\n'.join(o) + '\n')
print('bytes: glow %d title %d url %d events %d' % (len(pack4(big)) + len(pack4(small)), len(title_rle), len(url_rle), len(EV) * 24))
