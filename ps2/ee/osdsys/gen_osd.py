#!/usr/bin/env python3
"""Generate the Orion PS2 boot-screen data (osd_assets.h).

Same design and timing as the other Orion BIOSes (see ../../../gba/gen_gba.py
in the repo), drawn for a 640x448 PS2 screen. Textures are 32-bit RGBA for
the GS (alpha 0..128, where 128 is opaque).
"""
import os, math
import numpy as np
from PIL import Image, ImageDraw, ImageFont

HERE = os.path.dirname(os.path.abspath(__file__))
FONT = '/usr/share/fonts/truetype/google-fonts/ofl/montserrat/Montserrat[wght].ttf'
W, H = 640, 448

STARS = [(9, 6), (31, 8), (31, 33), (11, 34), (16, 20), (20, 19.4), (24, 18.8)]
BIG = [1, 1, 1, 1, 0, 0, 0]
LINES = [(0, 4), (1, 6), (4, 3), (6, 2)]
S, CX, CY = 8.0, 320, 150
def pos(i):
    mx, my = STARS[i]
    return CX + (mx - 20) * S, CY + (my - 20) * S

STAR_FRAMES = [16, 28, 40, 52, 66, 72, 78]
LINE_START, LINE_FRAMES, LINE_STAGGER = 86, 20, [0, 0, 16, 16]
SWELL, HIT, URL_AT, SHINE_AT, DONE = 104, 142, 164, 172, 222
SKY = (4, 5, 14)

def lerp(a, b, t): return tuple(a[i] + (b[i] - a[i]) * t for i in range(3))
def star_col(t):
    if t < 0.35: return lerp((255, 70, 0), (255, 70, 0), 0)
    if t < 0.7: return lerp((255, 70, 0), (255, 170, 90), (t - 0.35) / 0.35)
    return lerp((255, 170, 90), (255, 255, 255), (t - 0.7) / 0.3)

def glow(size, rc, rh):
    c = (size - 1) / 2
    y, x = np.mgrid[0:size, 0:size]
    dx, dy = x - c, y - c; r = np.hypot(dx, dy)
    v = np.exp(-(r / rc) ** 2) + 0.5 * np.exp(-(r / rh) ** 2)
    v += 0.75 * (np.exp(-(dy / 1.4) ** 2) + np.exp(-(dx / 1.4) ** 2)) * np.exp(-(r / (size * 0.42)) ** 2)
    return np.clip(v * 11 / 15, 0, 1)

def rgba_glow(a):
    out = np.zeros(a.shape + (4,), np.uint8)
    for yy in range(a.shape[0]):
        for xx in range(a.shape[1]):
            t = a[yy, xx]; c = star_col(t)
            out[yy, xx] = [int(c[0]), int(c[1]), int(c[2]), int(round(min(1, t * 1.15) * 128))]
    return out

big = rgba_glow(glow(64, 5.0, 12.0))
# soft round haze for the swell behind the wordmark
_y, _x = np.mgrid[0:64, 0:64]
_r = np.hypot(_x - 31.5, _y - 31.5) / 32
haze = np.zeros((64, 64, 4), np.uint8)
haze[..., 0], haze[..., 1], haze[..., 2] = 255, 150, 60
haze[..., 3] = np.round(np.clip(np.exp(-(_r / 0.45) ** 2) - 0.02, 0, 1) * 128).astype(np.uint8)
small = rgba_glow(glow(32, 3.2, 7.0))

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
    img = img.resize(((img.width + ss - 1) // ss, (img.height + ss - 1) // ss), Image.LANCZOS)
    return np.asarray(img, np.float32) / 255

def colour_text(a, top, bottom):
    h = a.shape[0]
    out = np.zeros(a.shape + (4,), np.uint8)
    for yy in range(h):
        c = lerp(top, bottom, yy / max(1, h - 1))
        out[yy, :, 0], out[yy, :, 1], out[yy, :, 2] = int(c[0]), int(c[1]), int(c[2])
    out[:, :, 3] = np.round(a * 128).astype(np.uint8)
    return out

title = colour_text(render('ORION', 75, 640, 24), (255, 238, 120), (230, 140, 10))
url = colour_text(render('orion.frjoga.com', 32, 560, 1.6), (120, 190, 255), (80, 150, 240))
TY, UY = 300, 384
TX = (W - title.shape[1]) // 2
UX = (W - url.shape[1]) // 2

# constellation lines, trimmed so they stop short of the stars
lines = []
for li, (a, b) in enumerate(LINES):
    (x0, y0), (x1, y1) = pos(a), pos(b)
    dx, dy = x1 - x0, y1 - y0; L = math.hypot(dx, dy)
    ra, rb = (22 if BIG[a] else 13), (22 if BIG[b] else 13)
    lines.append((x0 + dx * ra / L, y0 + dy * ra / L, x1 - dx * rb / L, y1 - dy * rb / L, LINE_START + LINE_STAGGER[li]))

# background dust, kept away from everything else
rng = np.random.default_rng(0x0b10)
occ = np.zeros((H, W), bool)
for i in range(7):
    x, y = pos(i); r = 36 if BIG[i] else 20
    occ[max(0, int(y) - r):int(y) + r, max(0, int(x) - r):int(x) + r] = True
occ[TY - 10:TY + title.shape[0] + 10, TX - 10:TX + title.shape[1] + 10] = True
occ[UY - 10:UY + url.shape[0] + 10, UX - 10:UX + url.shape[1] + 10] = True
for (x0, y0, x1, y1, _) in lines:
    for k in range(101):
        x, y = int(x0 + (x1 - x0) * k / 100), int(y0 + (y1 - y0) * k / 100)
        occ[max(0, y - 8):y + 9, max(0, x - 8):x + 9] = True
dust = []
while len(dust) < 150:
    x, y = int(rng.integers(4, W - 4)), int(rng.integers(4, H - 4))
    if occ[y, x] or any(abs(x - a) + abs(y - b) < 22 for a, b, _ in dust): continue
    dust.append((x, y, int(rng.integers(0, 4))))

# memory card prompt lines (white text; the button glyphs in their colours)
SYM = '/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf'
def render_seg(text, size, weight, font=FONT, ss=4):
    f = ImageFont.truetype(font, size * ss)
    if font == FONT:
        try: f.set_variation_by_axes([weight])
        except Exception: pass
    asc, desc = f.getmetrics()
    img = Image.new('L', (int(f.getlength(text)) + 8 * ss, int(size * 1.6) * ss), 0)
    ImageDraw.Draw(img).text((4 * ss, int(size * 1.6) * ss - (asc + desc) - 2 * ss), text, font=f, fill=255)
    img = img.resize((img.width // ss, img.height // ss), Image.LANCZOS)
    return np.asarray(img, np.float32) / 255
def line(segs, size=22):
    parts = []
    for text, col, font in segs:
        a = render_seg(text, size, 520, font)
        out = np.zeros(a.shape + (4,), np.uint8)
        out[..., 0], out[..., 1], out[..., 2] = col
        out[..., 3] = np.round(a * 128).astype(np.uint8)
        parts.append(out)
    img = np.concatenate(parts, axis=1)
    cols = np.where(img[..., 3].max(axis=0) > 0)[0]
    return img[:, max(0, cols[0] - 2):cols[-1] + 3]
WHITE, CROSS, CIRCLE = (235, 238, 255), (120, 170, 255), (255, 110, 110)
MSGS = [
    line([('Memory card in slot 1 is not formatted', WHITE, FONT)]),
    line([('Memory card in slot 2 is not formatted', WHITE, FONT)]),
    line([('Press ', WHITE, FONT), ('\u2715', CROSS, SYM), (' to format,  ', WHITE, FONT),
          ('\u25cb', CIRCLE, SYM), (' to skip  (formats itself in 10 s)', WHITE, FONT)], size=20),
    line([('Formatting the memory card...', WHITE, FONT)]),
    line([('Memory card formatted', WHITE, FONT)]),
    line([('Formatting failed', (255, 150, 150), FONT)]),
]

# region / language menu, shown when the boot screen has played (one page
# row high each: MENU_H <= 32). Order must match REGIONS / LANGS in osdsys.c.
GOLD, DIM = (255, 214, 120), (140, 150, 185)
def menu_row(label, value):
    return line([(label, WHITE, FONT), ('  \u25c0  ', DIM, SYM), (value, GOLD, FONT), ('  \u25b6', DIM, SYM)], size=19)
REGION_NAMES = ['Auto (from the disc)', 'USA', 'Europe', 'Japan', 'Asia']
LANG_NAMES = ['English', 'Fran\u00e7ais', 'Deutsch', 'Espa\u00f1ol', 'Italiano', 'Nederlands', 'Portugu\u00eas', 'Japanese']
MENU = [menu_row('Region', n) for n in REGION_NAMES] + [menu_row('Language', n) for n in LANG_NAMES]
MENU.append(line([('\u2191\u2193', CROSS, SYM), (' choose   ', WHITE, FONT), ('\u2190\u2192', CROSS, SYM),
                  (' change   ', WHITE, FONT), ('\u2715', CROSS, SYM), (' start  (starts itself in 10 s)', WHITE, FONT)], size=16))

# ---- emit
def words(img):
    a = img.astype(np.uint32)
    v = a[..., 0] | (a[..., 1] << 8) | (a[..., 2] << 16) | (a[..., 3] << 24)
    return [int(x) for x in v.flatten()]
def arr(name, ctype, vals, per=12, fmt='%d'):
    vals = list(vals)
    body = ',\n'.join('  ' + ','.join(fmt % v for v in vals[i:i + per]) for i in range(0, len(vals), per))
    return 'static const %s %s[%d] __attribute__((aligned(16))) = {\n%s\n};\n' % (ctype, name, len(vals), body)
def pad_w(img):   # GS image transfers want widths that are a multiple of 4 pixels... keep 16 bytes
    w = (img.shape[1] + 3) & ~3
    out = np.zeros((img.shape[0], w, 4), np.uint8); out[:, :img.shape[1]] = img; return out
title_p, url_p = pad_w(title), pad_w(url)
o = ['/* Generated by gen_osd.py - do not edit. */']
for k, v in [('LINE_FRAMES', LINE_FRAMES), ('SWELL', SWELL), ('HIT', HIT), ('URL_AT', URL_AT), ('SHINE_AT', SHINE_AT),
             ('DONE', DONE), ('TX', TX), ('TY', TY), ('TW', title_p.shape[1]), ('TH', title_p.shape[0]),
             ('UX', UX), ('UY', UY), ('UW', url_p.shape[1]), ('UH', url_p.shape[0]), ('NUM_DUST', len(dust))]:
    o.append('#define %s %d' % (k, v))
o.append('#define SKY_R %d\n#define SKY_G %d\n#define SKY_B %d' % SKY)
o.append(arr('star_frames', 'unsigned short', STAR_FRAMES))
o.append(arr('star_big', 'unsigned char', BIG))
o.append(arr('star_xy16', 'unsigned short', [int(round(c * 16)) for i in range(7) for c in pos(i)]))
o.append(arr('line_def', 'unsigned short', [v for l in lines for v in (int(round(l[0] * 16)), int(round(l[1] * 16)), int(round(l[2] * 16)), int(round(l[3] * 16)), l[4])]))
o.append(arr('dust', 'unsigned short', [v for d in dust for v in d]))
o.append(arr('tex_big', 'unsigned int', words(big), fmt='0x%08x', per=8))
o.append(arr('tex_haze', 'unsigned int', words(haze), fmt='0x%08x', per=8))
o.append(arr('tex_small', 'unsigned int', words(small), fmt='0x%08x', per=8))
o.append(arr('tex_title', 'unsigned int', words(title_p), fmt='0x%08x', per=8))
o.append(arr('tex_url', 'unsigned int', words(url_p), fmt='0x%08x', per=8))
MSG_H = max(m.shape[0] for m in MSGS)
msg_p = []
for m in MSGS:
    w = (m.shape[1] + 63) & ~63          # whole 64-pixel buffer widths
    out = np.zeros((MSG_H, w, 4), np.uint8); out[:m.shape[0], :m.shape[1]] = m
    msg_p.append(out)
o.append('#define NUM_MSG %d\n#define MSG_H %d' % (len(msg_p), MSG_H))
o.append(arr('msg_w', 'unsigned short', [m.shape[1] for m in msg_p]))
o.append(arr('msg_vis', 'unsigned short', [m.shape[1] for m in MSGS]))
o.append(arr('tex_msg', 'unsigned int', [v for m in msg_p for v in words(m)], fmt='0x%08x', per=8))
MENU_H = max(m.shape[0] for m in MENU)
assert MENU_H <= 32, MENU_H
menu_p = []
for m in MENU:
    w = (m.shape[1] + 63) & ~63
    out = np.zeros((MENU_H, w, 4), np.uint8); out[:m.shape[0], :m.shape[1]] = m
    menu_p.append(out)
o.append('#define NUM_MENU %d\n#define MENU_H %d\n#define NUM_REGIONS %d\n#define NUM_LANGS %d' % (len(menu_p), MENU_H, len(REGION_NAMES), len(LANG_NAMES)))
o.append(arr('menu_w', 'unsigned short', [m.shape[1] for m in menu_p]))
o.append(arr('menu_vis', 'unsigned short', [m.shape[1] for m in MENU]))
o.append(arr('tex_menu', 'unsigned int', [v for m in menu_p for v in words(m)], fmt='0x%08x', per=8))
# runtime font for the memory card screen: ASCII 32-126 plus button symbols
# at codes 1-8 (cross, circle, triangle, square, up, down, left, right), in
# 20x24 cells, 25 a row, white with coverage in alpha (tinted when drawn)
FONT_SIZE, CELL_W, CELL_H, PER_ROW = 17, 20, 24, 25
SYMS = {1: '\u2715', 2: '\u25cb', 3: '\u25b3', 4: '\u25a1', 5: '\u25b2', 6: '\u25bc', 7: '\u25c0', 8: '\u25b6'}
def glyph(ch, ss=4):
    sym = ord(ch) > 127
    f = ImageFont.truetype(SYM if sym else FONT, (FONT_SIZE - (3 if sym else 0)) * ss)
    if not sym:
        try: f.set_variation_by_axes([520])
        except Exception: pass
    img = Image.new('L', (CELL_W * ss, CELL_H * ss), 0)
    asc, desc = f.getmetrics()
    adv = f.getlength(ch)
    y = (CELL_H * ss - (asc + desc)) // 2 + (ss * 2 if sym else 0)
    ImageDraw.Draw(img).text((ss, y), ch, font=f, fill=255)
    img = img.resize((CELL_W, CELL_H), Image.LANCZOS)
    return np.asarray(img, np.float32) / 255, int(round(adv / ss)) + (2 if sym else 0)
codes = list(range(1, 9)) + list(range(32, 127))
FONT_ROWS = (128 + PER_ROW - 1) // PER_ROW
font_img = np.zeros((FONT_ROWS * CELL_H, 512, 4), np.uint8)
font_adv = [0] * 128
for c in codes:
    a, adv = glyph(SYMS.get(c, chr(c)))
    gx, gy = (c % PER_ROW) * CELL_W, (c // PER_ROW) * CELL_H
    font_img[gy:gy + CELL_H, gx:gx + CELL_W, :3] = 255
    font_img[gy:gy + CELL_H, gx:gx + CELL_W, 3] = np.round(a * 128).astype(np.uint8)
    font_adv[c] = min(adv, CELL_W - 1)
o.append('#define FONT_CW %d\n#define FONT_CH %d\n#define FONT_PER_ROW %d\n#define FONT_TH %d' % (CELL_W, CELL_H, PER_ROW, font_img.shape[0]))
o.append(arr('font_adv', 'unsigned char', font_adv))
o.append(arr('tex_font', 'unsigned int', words(font_img), fmt='0x%08x', per=8))
# GS memory: textures start at block 9664 (TBP_MSG); 16384 blocks in all
blocks = sum((m.shape[1] // 64) * ((MSG_H + 31) // 32) * 32 for m in msg_p) + sum((m.shape[1] // 64) * 32 for m in menu_p)
blocks += 8 * font_img.shape[0] // 32 * 32 if font_img.shape[0] % 32 == 0 else 8 * ((font_img.shape[0] + 31) // 32) * 32
assert 9664 + blocks <= 16384, blocks
print('menu', len(menu_p), 'MENU_H', MENU_H, 'texture blocks end at', 9664 + blocks)
open(os.path.join(HERE, 'osd_assets.h'), 'w').write('\n'.join(o) + '\n')
print('title', title_p.shape, 'url', url_p.shape, 'TX', TX, 'UX', UX)
