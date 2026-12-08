#!/usr/bin/env python3
"""Generate the Orion-CD-Bios boot-screen assets.

Writes (all generated from scratch, nothing copied from any console ROM):
  src/gen/tiles.bin   4bpp Mega Drive VDP tiles (8x8, 32 bytes each)
  src/gen/pcm.bin     RF5C164 PCM wave RAM image (sign-magnitude 8-bit samples)
  src/gen/assets.inc  GNU as constants (shared by both CPUs)
  src/gen/assets.s    GNU as tables: tilemap runs, line reveal, stars, palettes, sound events
  preview/*.png/.wav  previews

Screen: 320x224 (H40), planes 64x32 cells. Plane A holds the lines, the
wordmark, the URL and the no-disc message; plane B holds the dust. The seven
stars are sprites. Palettes:
  0: lines (1-3), dust (4-5), message (8)
  1: ORION wordmark (1-6)
  2: URL (1-3)
  3: stars: normal (1-3), flash (4-6), twinkle (7-9)
The constellation geometry comes from the orion.frjoga.com mark (40x40 viewBox),
the same data the Master System and PS1 versions use.
"""
import os, math, random
import numpy as np
from PIL import Image, ImageDraw, ImageFont

HERE = os.path.dirname(os.path.abspath(__file__))
GEN = os.path.join(HERE, 'src', 'gen'); os.makedirs(GEN, exist_ok=True)
PREV = os.path.join(HERE, 'preview'); os.makedirs(PREV, exist_ok=True)
FONT = '/usr/share/fonts/truetype/google-fonts/ofl/montserrat/Montserrat[wght].ttf'
W, H = 320, 224
PLANE_A, PLANE_B = 0xC000, 0xE000
PW = 64                                  # plane width in cells

STARS = [(9, 6, 2.4), (31, 8, 2.2), (31, 33, 2.6), (11, 34, 2.2),
         (16, 20, 1.8), (20, 19.4, 1.8), (24, 18.8, 1.8)]
LINES = [(0, 4), (1, 6), (4, 3), (6, 2)]
STAR_FRAMES = [36, 50, 64, 78, 96, 104, 112]
LINE_START = 120                         # lines draw from here (two pairs, 18 frames apart)
HIT = 195                                # ORION lands (3.25 s at 60 Hz)
S, CX, CY = 3.9, 160, 74
def pos(i):
    mx, my, _ = STARS[i]
    return CX + (mx - 20) * S, CY + (my - 20) * S

# ----------------------------------------------------------------------------- tiles
tiles = [bytes(32)]
tindex = {tiles[0]: 0}
def tile4(px):
    out = bytearray()
    for r in range(8):
        for c in range(0, 8, 2):
            out.append(((px[r][c] & 15) << 4) | (px[r][c + 1] & 15))
    return bytes(out)
def add(px):
    t = tile4(px)
    if t not in tindex:
        tindex[t] = len(tiles); tiles.append(t)
    return tindex[t]
def nt(pal, t, prio=0):
    return (prio << 15) | (pal << 13) | t

# lines: antialiased (3 shades), revealed one cell at a time
def wu(x0, y0, x1, y1):
    """Return list of (x, y, coverage, t) along the segment."""
    pts = []
    n = int(max(abs(x1 - x0), abs(y1 - y0)) * 2) + 1
    for k in range(n + 1):
        t = k / n
        x = x0 + (x1 - x0) * t; y = y0 + (y1 - y0) * t
        if abs(x1 - x0) > abs(y1 - y0):
            yi = math.floor(y); f = y - yi
            pts += [(round(x), yi, 1 - f, t), (round(x), yi + 1, f, t)]
        else:
            xi = math.floor(x); f = x - xi
            pts += [(xi, round(y), 1 - f, t), (xi + 1, round(y), f, t)]
    return pts
linecov = {}                             # li -> {(cx,cy): {'t': first t, 'px': {(x,y): cov}}}
for li, (a, b) in enumerate(LINES):
    (x0, y0), (x1, y1) = pos(a), pos(b)
    d = {}
    for x, y, c, t in wu(x0, y0, x1, y1):
        if c < 0.2: continue
        cell = d.setdefault((x // 8, y // 8), {'t': t, 'px': {}})
        cell['t'] = min(cell['t'], t)
        cell['px'][(x % 8, y % 8)] = max(cell['px'].get((x % 8, y % 8), 0), c)
    linecov[li] = d
REVEAL_OFS = [0, 0, 18, 18]
events = sorted((LINE_START + REVEAL_OFS[li] + int(info['t'] * 17), li, cell)
                for li in range(4) for cell, info in linecov[li].items())
shown = {}
reveal = []
for fr, li, cell in events:
    shown.setdefault(cell, set()).add(li)
    px = [[0] * 8 for _ in range(8)]
    for l in shown[cell]:
        for (x, y), c in linecov[l].get(cell, {'px': {}})['px'].items():
            v = 1 if c > 0.7 else 2 if c > 0.45 else 3     # 1 = brightest
            px[y][x] = v if px[y][x] == 0 else min(px[y][x], v)
    reveal.append((fr, PLANE_A + (cell[1] * PW + cell[0]) * 2, nt(0, add(px))))
line_cells = set(shown)

# text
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

runs = []                                # (vram addr, [name table words])
busy = set(line_cells)
def place(arr, x0, y0, pal, mapper, plane=PLANE_A):
    h, w = arr.shape
    big = np.zeros((H + 8, W + 8), np.float32); big[y0:y0 + h, x0:x0 + w] = arr
    for ty in range(y0 // 8, (y0 + h + 7) // 8):
        row = []
        for tx in range(x0 // 8, (x0 + w + 7) // 8):
            px = mapper(big[ty * 8:ty * 8 + 8, tx * 8:tx * 8 + 8])
            row.append(nt(pal, add(px.tolist())) if px.any() else 0)
            busy.add((tx, ty))
        runs.append((plane + (ty * PW + x0 // 8) * 2, row))
title = render('ORION', 30, 620, 9)
TY = 142
place(title, (W - title.shape[1]) // 2, TY, 1,
      lambda c: np.where(c < 0.12, 0, 1 + np.digitize(c, [0.3, 0.45, 0.6, 0.75, 0.9])).astype(int))
url = render('orion.frjoga.com', 12, 560, 0.8, ss=6)
UY = 186
place(url, (W - url.shape[1]) // 2, UY, 2,
      lambda c: np.where(c < 0.25, 0, 1 + np.digitize(c, [0.5, 0.75])).astype(int))
msg = render('INSERT A GAME DISC', 9, 640, 2.2, ss=6)
MY = 206
msg_start = len(runs)
place(msg, (W - msg.shape[1]) // 2, MY, 0, lambda c: np.where(c >= 0.4, 8, 0).astype(int))
msg_runs = runs[msg_start:]; runs = runs[:msg_start]

# dust on plane B
rng = random.Random(0x0b0d1a)
for i in range(7):
    x, y = pos(i); busy |= {(int(x) // 8 + dx, int(y) // 8 + dy) for dx in (-1, 0, 1) for dy in (-1, 0, 1)}
dust = []
while len(dust) < 56:
    cx, cy = rng.randrange(1, 39), rng.randrange(1, 27)
    if (cx, cy) in busy or any(abs(cx - a) + abs(cy - b) < 3 for a, b in dust): continue
    dust.append((cx, cy))
for (cx, cy) in dust:
    px = [[0] * 8 for _ in range(8)]
    px[rng.randrange(1, 7)][rng.randrange(1, 7)] = 4 + rng.randrange(2)
    runs.append((PLANE_B + (cy * PW + cx) * 2, [nt(0, add(px))]))

# star sprites: 16x16 (2x2, column-major for the VDP) and 8x8, three colour sets
def glow(size, rc, rh):
    c = (size - 1) / 2; a = np.zeros((size, size), int)
    for y in range(size):
        for x in range(size):
            dx, dy = x - c, y - c; r = math.hypot(dx, dy)
            v = math.exp(-(r / rc) ** 2) + 0.55 * math.exp(-(r / rh) ** 2)
            v += 0.7 * (math.exp(-(dy / 0.6) ** 2) + math.exp(-(dx / 0.6) ** 2)) * math.exp(-(r / (size * 0.42)) ** 2)
            a[y, x] = 3 if v > 0.9 else 2 if v > 0.45 else 1 if v > 0.18 else 0
    return a
big = np.zeros((16, 16), int); big[0:15, 0:15] = glow(15, 1.6, 4.0)
small = np.zeros((8, 8), int); small[0:7, 0:7] = glow(7, 1.0, 2.2)
STAR_TILE = len(tiles)
for setno in range(3):                   # per set: 4 big tiles (column-major) + 1 small
    m = lambda a: np.where(a > 0, (4 - a) + 3 * setno, 0)   # 1 = core (brightest)
    for qx, qy in ((0, 0), (0, 1), (1, 0), (1, 1)):
        tiles.append(tile4(m(big[qy * 8:qy * 8 + 8, qx * 8:qx * 8 + 8]).tolist()))
    tiles.append(tile4(m(small).tolist()))
print('tiles', len(tiles), 'reveal', len(reveal))
assert len(tiles) < 0x500

# ----------------------------------------------------------------------------- palettes
def c9(r, g, b):                         # 0..7 per channel -> VDP CRAM word
    return (b << 9) | (g << 5) | (r << 1)
PAL = [[0] * 16 for _ in range(4)]
PAL[0][1], PAL[0][2], PAL[0][3] = c9(6, 3, 1), c9(4, 2, 1), c9(2, 1, 0)
PAL[0][4], PAL[0][5] = c9(2, 2, 3), c9(4, 4, 5)
PAL[0][8] = c9(7, 7, 7)
for i, (r, g, b) in enumerate([(2, 1, 0), (4, 2, 0), (5, 4, 0), (7, 5, 1), (7, 6, 2), (7, 7, 4)]):
    PAL[1][1 + i] = c9(r, g, b)
PAL[2][1], PAL[2][2], PAL[2][3] = c9(3, 5, 7), c9(2, 4, 6), c9(1, 2, 4)
for k, cols in enumerate([[(7, 7, 7), (7, 5, 2), (5, 2, 0)],     # normal: white core, orange glow
                          [(7, 7, 7), (7, 7, 6), (7, 6, 4)],     # flash
                          [(7, 6, 5), (5, 3, 1), (3, 1, 0)]]):   # twinkle (dimmer)
    for j, (r, g, b) in enumerate(cols):
        PAL[3][1 + 3 * k + j] = c9(r, g, b)

# ----------------------------------------------------------------------------- sound
PCM_CLOCK = 12500000 / 384               # RF5C164 output rate (Hz)

def bell(freq, dur, rate, partials=((1, 1.0, 1.0), (2.0, 0.35, 1.6), (3.0, 0.18, 2.4), (4.16, 0.12, 3.2), (5.43, 0.06, 4.0))):
    t = np.arange(int(dur * rate)) / rate
    out = np.zeros_like(t)
    for ratio, amp, dk in partials:
        f = freq * ratio
        if f > rate / 2.2: continue
        out += amp * np.sin(2 * np.pi * f * t + 0.3 * np.sin(2 * np.pi * 5.1 * t)) * np.exp(-t * 3.2 * dk)
    return out * np.minimum(1, t / 0.003)

def reverb(x, rate, seconds=1.6, mix=0.35, seed=7):
    r = np.random.default_rng(seed)
    n = int(seconds * rate); t = np.arange(n) / rate
    ir = r.standard_normal(n) * np.exp(-t * 6.0 / seconds)
    ir[:int(0.012 * rate)] = 0
    ir = np.convolve(ir, np.ones(4) / 4, 'same'); ir /= np.sqrt(np.sum(ir ** 2))
    L = len(x) + n; N = 1 << int(np.ceil(np.log2(L)))
    wet = np.fft.irfft(np.fft.rfft(x, N) * np.fft.rfft(ir, N), N)[:L]
    return np.concatenate([x, np.zeros(n)]) * (1 - mix) + wet * mix * 1.2

def note(n): return 440.0 * 2 ** ((n - 69) / 12)
def lowpass(x, cutoff, rate):
    a = np.exp(-2 * np.pi * cutoff / rate); y = np.zeros_like(x); s = 0.0
    for i, v in enumerate(x):
        s = (1 - a) * v + a * s; y[i] = s
    return y
def normalize(x, peak=0.95): return x * (peak / (np.max(np.abs(x)) + 1e-9))

PING_RATE, PING_BASE = 14000, 880.0
ping = reverb(bell(PING_BASE, 0.9, PING_RATE), PING_RATE, 0.7, 0.25)[:int(1.1 * PING_RATE)]
ping *= np.minimum(1, (len(ping) - np.arange(len(ping))) / (0.05 * PING_RATE))
ping = normalize(ping, 0.95)

REV_RATE, REV_HIT = 12000, 0.75
R = REV_RATE
t = np.arange(int(3.4 * R)) / R
nrng = np.random.default_rng(3)
swell_env = np.where(t < REV_HIT, (t / REV_HIT) ** 3, 0)
noise = nrng.standard_normal(len(t)); sweep = np.zeros_like(t); s = 0.0
for i in range(len(t)):
    fc = 300 + 4500 * min(1, t[i] / REV_HIT) ** 2
    a = np.exp(-2 * np.pi * fc / R); s = (1 - a) * noise[i] + a * s; sweep[i] = s
gliss = np.sin(2 * np.pi * np.cumsum(220 * 2 ** (np.minimum(t, REV_HIT) / REV_HIT * 2)) / R) * swell_env * 0.25
th = np.maximum(0, t - REV_HIT); on = (t >= REV_HIT).astype(np.float64)
boom = np.sin(2 * np.pi * np.cumsum(45 + 70 * np.exp(-th * 9)) / R) * np.exp(-th * 2.6) * on * 0.9
chord = np.zeros_like(t)
for n_, amp in ((50, 0.5), (57, 0.45), (62, 0.42), (66, 0.38), (69, 0.34), (76, 0.26)):
    for hm, ha in ((1, 1.0), (2, 0.45), (3, 0.22), (4, 0.1)):
        if note(n_) * hm > R / 2.2: continue
        for det in (-0.004, 0.004):
            chord += amp * ha * np.sin(2 * np.pi * note(n_) * hm * (1 + det) * th) * 0.5
chord *= np.exp(-th * 0.9) * np.minimum(1, th / 0.01) * on * 0.35
# The sparkle bells are not mixed in here: at 12 kHz, under the saturation
# below, they came out as one dull bell. They are played live on the PCM chip
# instead, from the 14 kHz ping sample (see sparkle in the sound events).
rev = sweep * swell_env * 1.4 + gliss + boom + lowpass(chord, 4500, R)
rev = reverb(rev, R, 2.2, 0.4)[:int(4.0 * R)]
rev *= np.minimum(1, (len(rev) - np.arange(len(rev))) / (0.4 * R))
rev = normalize(rev, 1.0); rev = np.tanh(rev * 2.6) / np.tanh(2.6); rev = normalize(rev, 0.95)

def sm8(x):
    """float -> RF5C164 sign-magnitude bytes (bit 7 set = positive); 0xFF is the loop marker."""
    m = np.clip(np.round(np.abs(x) * 126), 0, 126).astype(np.uint8)
    return bytes(np.where(x >= 0, 0x80 | m, m).astype(np.uint8))
PING_ADDR, REV_ADDR = 0x0000, 0x4000
# 8 end markers: the sparkle plays the ping up to 4x faster, so the chip steps
# over more than one byte per output sample and could miss a single marker
# (and run on into the next sound).
ping_b = sm8(ping) + b'\xff' * 8
rev_b = sm8(rev) + b'\xff'
assert len(ping_b) <= REV_ADDR and REV_ADDR + len(rev_b) <= 0x10000, (len(ping_b), len(rev_b))
pcm = bytearray(b'\x80' * (REV_ADDR + len(rev_b)))
pcm[PING_ADDR:PING_ADDR + len(ping_b)] = ping_b
pcm[REV_ADDR:REV_ADDR + len(rev_b)] = rev_b
pcm += b'\x80' * ((-len(pcm)) % 4096)    # whole 4 KB banks
PING_END, REV_END = PING_ADDR + len(ping_b) - 1, REV_ADDR + len(rev_b) - 1

def fd(rate, ratio=1.0): return int(round(2048 * rate / PCM_CLOCK * ratio))
NOTES = [note(n) for n in (74, 78, 81, 86, 88, 90, 93)]      # D major pentatonic, rising
sound = []                               # (frame, op, fd, pan, env)
for i, (f, hz) in enumerate(zip(STAR_FRAMES, NOTES)):
    x, _ = pos(i)
    p = (x - CX) / 110                   # -1 (left) .. +1 (right)
    left = max(1, min(15, round(15 * min(1, 1 - p))))
    right = max(1, min(15, round(15 * min(1, 1 + p))))
    sound.append((f, 1, fd(PING_RATE, hz / PING_BASE), (right << 4) | left, 0xB0))
sound.append((HIT - int(REV_HIT * 60), 2, fd(REV_RATE), 0xFF, 0xFF))
# Sparkle as the URL fades in (30 frames after the hit), as in the GBA, PS1 and
# PS2 boot sounds: six rising bells, alternating right/left, each quieter.
URL_AT = HIT + 30
for k, hz in enumerate([1174.7, 1480.0, 1760.0, 2349.3, 2793.8, 3520.0]):
    pan = 0x6F if k & 1 else 0xF6        # (right << 4) | left: odd left, even right
    sound.append((URL_AT - 2 + k * 4, 1, fd(PING_RATE, hz / PING_BASE), pan, 0x98 - k * 0x0C))
sound.sort()

def wav(path, x, rate):
    import wave
    with wave.open(path, 'wb') as w:
        w.setnchannels(1); w.setsampwidth(2); w.setframerate(rate)
        w.writeframes((np.clip(x, -1, 1) * 32767).astype('<i2').tobytes())
wav(os.path.join(PREV, 'ping.wav'), ping, PING_RATE)
wav(os.path.join(PREV, 'reveal.wav'), rev, REV_RATE)

# ----------------------------------------------------------------------------- preview
def cram_rgb(w):
    return (((w >> 1) & 7) * 36, ((w >> 5) & 7) * 36, ((w >> 9) & 7) * 36)
pv = np.zeros((H, W, 3), np.uint8)
def blit(addr, word, plane):
    a = (addr - plane) // 2; tx, ty = a % PW, a // PW
    if tx >= 40 or ty >= 28: return
    d = tiles[word & 0x7FF]; pal = (word >> 13) & 3
    for r in range(8):
        for c in range(8):
            v = (d[r * 4 + c // 2] >> (4 if c % 2 == 0 else 0)) & 15
            if v: pv[ty * 8 + r, tx * 8 + c] = cram_rgb(PAL[pal][v])
for addr, row in runs:
    plane = PLANE_B if addr >= PLANE_B else PLANE_A
    for i, w in enumerate(row):
        if w: blit(addr + 2 * i, w, plane)
for fr, addr, w in reveal: blit(addr, w, PLANE_A)
for i in range(7):
    x, y = pos(i); g = big if i < 4 else small; sz = 16 if i < 4 else 8
    x0, y0 = int(round(x)) - sz // 2, int(round(y)) - sz // 2
    for yy in range(sz):
        for xx in range(sz):
            if g[yy, xx]: pv[y0 + yy, x0 + xx] = cram_rgb(PAL[3][4 - g[yy, xx]])
Image.fromarray(pv).resize((W * 2, H * 2), Image.NEAREST).save(os.path.join(PREV, 'screen.png'))

# ----------------------------------------------------------------------------- emit
open(os.path.join(GEN, 'tiles.bin'), 'wb').write(b''.join(tiles))
open(os.path.join(GEN, 'pcm.bin'), 'wb').write(bytes(pcm))
def words(vals):
    return '\n'.join('\t.word ' + ','.join('0x%04X' % (v & 0xFFFF) for v in vals[i:i + 12]) for i in range(0, len(vals), 12))
L = ['| Generated by gen_assets.py - do not edit.',
     '\t.equ NUM_TILES, %d' % len(tiles), '\t.equ STAR_TILE, %d' % STAR_TILE,
     '\t.equ HIT_FRAME, %d' % HIT, '\t.equ PCM_PING_ST, 0x%02X' % (PING_ADDR >> 8),
     '\t.equ PCM_PING_END, 0x%04X' % PING_END, '\t.equ PCM_REV_ST, 0x%02X' % (REV_ADDR >> 8),
     '\t.equ PCM_REV_END, 0x%04X' % REV_END, '\t.equ PCM_BANKS, %d' % (len(pcm) // 4096)]
open(os.path.join(GEN, 'assets.inc'), 'w').write('\n'.join(L) + '\n')
L = ['| Generated by gen_assets.py - do not edit.', '\t.section .rodata', '\t.even']
def runlist(name, rl):
    out = []
    for addr, row in rl:
        while row and row[0] == 0: addr += 2; row = row[1:]
        while row and row[-1] == 0: row = row[:-1]
        if row: out += [addr, len(row)] + row
    out += [0]
    L.append(name + ':  | VRAM addr, count, name table words... (0 = end)'); L.append(words(out))
runlist('nt_runs', runs)
runlist('msg_runs', msg_runs)
rv = []
for fr, addr, w in reveal: rv += [fr, addr, w]
rv += [0xFFFF]
L.append('reveal_tab:  | frame, VRAM addr, name table word (0xFFFF = end)'); L.append(words(rv))
st = []
for i in range(7):
    x, y = pos(i); sz = 16 if i < 4 else 8
    st += [int(round(x)) - sz // 2 + 128, int(round(y)) - sz // 2 + 128, 1 if i < 4 else 0, STAR_FRAMES[i]]
L.append('star_tab:  | sprite x, sprite y, big, appear frame'); L.append(words(st))
L.append('base_pal:  | 4 palettes x 16 CRAM words at full brightness')
L.append(words([c for p in PAL for c in p]))
L.append('sound_tab:  | frame, op (1 ping, 2 reveal), FD, pan, env (frame 0xFFFF = end)')
L.append(words([v for e in sound for v in e] + [0xFFFF]))
L.append('fade_tab:  | fade_tab[level*8 + c] = c*level/16, level 0..16')
L.append('\n'.join('\t.byte ' + ','.join(str((c * lv) // 16) for c in range(8)) for lv in range(17)))
L.append('flash_tab:  | flash_tab[w*8 + c] = c + (7-c)*w/16, w 0..16')
L.append('\n'.join('\t.byte ' + ','.join(str(c + ((7 - c) * w) // 16) for c in range(8)) for w in range(17)))
L.append('\t.even')
open(os.path.join(GEN, 'assets.s'), 'w').write('\n'.join(L) + '\n')
print('pcm', len(pcm), 'ping', len(ping_b), 'reveal', len(rev_b), 'sound events', len(sound))
