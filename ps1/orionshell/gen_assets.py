#!/usr/bin/env python3
"""Generate the Orion boot-screen assets: 4bpp textures + PS-ADPCM sound effects.

Writes assets.c / assets.h next to this script, plus preview PNG/WAV files in ./preview.
Everything here is synthesized from scratch; the constellation geometry comes from
the orion.frjoga.com mark (orion-mark.svg, 40x40 viewBox).
"""
import os, struct, wave
import numpy as np
from PIL import Image, ImageDraw, ImageFont, ImageFilter

HERE = os.path.dirname(os.path.abspath(__file__))
PREV = os.path.join(HERE, 'preview')
os.makedirs(PREV, exist_ok=True)
FONT = '/usr/share/fonts/truetype/google-fonts/ofl/montserrat/Montserrat[wght].ttf'
RATE = 22050

# ----------------------------------------------------------------------------- textures
def font(size, weight):
    f = ImageFont.truetype(FONT, size)
    try:
        f.set_variation_by_axes([weight])
    except Exception:
        pass
    return f

def render_text(text, size, weight, spacing, ss=4):
    """Render tracked-out text supersampled, return float array 0..1 (h, w)."""
    f = font(size * ss, weight)
    widths = [f.getbbox(c)[2] - f.getbbox(c)[0] if c != ' ' else size * ss // 3 for c in text]
    adv = [f.getlength(c) for c in text]
    total = int(sum(adv) + spacing * ss * (len(text) - 1)) + 8 * ss
    asc, desc = f.getmetrics()
    img = Image.new('L', (total, asc + desc + 8 * ss), 0)
    d = ImageDraw.Draw(img)
    x = 4 * ss
    for c, a in zip(text, adv):
        d.text((x, 4 * ss), c, font=f, fill=255)
        x += a + spacing * ss
    bb = img.getbbox()
    img = img.crop((bb[0] - 2 * ss, bb[1] - 2 * ss, bb[2] + 2 * ss, bb[3] + 2 * ss))
    w = (img.width + ss - 1) // ss
    h = (img.height + ss - 1) // ss
    img = img.resize((w, h), Image.LANCZOS)
    return np.asarray(img, dtype=np.float32) / 255.0

def glow_blur(a, radius):
    im = Image.fromarray((a * 255).astype(np.uint8))
    return np.asarray(im.filter(ImageFilter.GaussianBlur(radius)), dtype=np.float32) / 255.0

def make_star(size=32):
    y, x = np.mgrid[0:size, 0:size].astype(np.float32)
    c = (size - 1) / 2
    dx, dy = x - c, y - c
    r = np.sqrt(dx * dx + dy * dy)
    core = np.exp(-(r / 2.2) ** 2)
    halo = np.exp(-(r / 7.0) ** 2) * 0.45
    spikes = (np.exp(-(dy / 0.7) ** 2) + np.exp(-(dx / 0.7) ** 2)) * np.exp(-(r / 11.0) ** 2) * 0.55
    v = np.clip(core + halo + spikes, 0, 1)
    v[r > c] = 0
    return v

def make_nebula(size=64):
    y, x = np.mgrid[0:size, 0:size].astype(np.float32)
    c = (size - 1) / 2
    r = np.sqrt((x - c) ** 2 + (y - c) ** 2) / c
    v = np.clip(1 - r, 0, 1) ** 2.2
    return v

def quant4(a):
    """float 0..1 -> 4-bit indices 0..15 with ordered dithering."""
    bayer = np.array([[0, 8, 2, 10], [12, 4, 14, 6], [3, 11, 1, 9], [15, 7, 13, 5]], np.float32) / 16 - 0.5
    h, w = a.shape
    t = np.tile(bayer, (h // 4 + 1, w // 4 + 1))[:h, :w]
    q = np.clip(np.floor(a * 15 + 0.5 + t * 0.6), 0, 15).astype(np.uint8)
    return q

class Atlas:
    """A 4bpp texture page region, 256 px wide (64 VRAM halfwords)."""
    def __init__(self, w, h):
        self.w, self.h = w, h
        self.idx = np.zeros((h, w), np.uint8)
        self.rects = {}
        self.cx = self.cy = self.rowh = 0
    def add(self, name, a):
        q = quant4(a)
        h, w = q.shape
        if self.cx + w > self.w:
            self.cx = 0; self.cy += self.rowh + 1; self.rowh = 0
        assert self.cy + h <= self.h, (name, self.cy, h)
        self.idx[self.cy:self.cy + h, self.cx:self.cx + w] = q
        self.rects[name] = (self.cx, self.cy, w, h)
        self.cx += w + 1; self.rowh = max(self.rowh, h)
    def halfwords(self):
        lo = self.idx[:, 0::2].astype(np.uint16)
        hi = self.idx[:, 1::2].astype(np.uint16)
        b = (lo | (hi << 4)).astype(np.uint8)  # 2 px per byte, low nibble = left pixel
        return b.reshape(self.h, self.w // 4, 2)

# gray ramp CLUT: index 0 transparent (0x0000), 1..15 grey with STP bit for blending
clut = [0] + [0x8000 | (v << 10) | (v << 5) | v for v in (round(k * 31 / 15) for k in range(1, 16))]

atlas = Atlas(256, 160)
title = render_text('ORION', 40, 600, 14)
atlas.add('title', np.clip(title * 1.0, 0, 1))
atlas.add('title_glow', np.clip(glow_blur(np.pad(title, 6), 4) * 1.6, 0, 1))
atlas.add('url', render_text('orion.frjoga.com', 11, 500, 1.2, ss=2))
atlas.add('nodisc', render_text('INSERT A GAME DISC', 9, 600, 2, ss=2))
atlas.add('star', make_star(32))
atlas.add('nebula', make_nebula(64))
for k, v in atlas.rects.items():
    print('atlas', k, v)
Image.fromarray((atlas.idx * 17).astype(np.uint8)).save(os.path.join(PREV, 'atlas.png'))

# ----------------------------------------------------------------------------- audio
def bell(freq, dur, partials=((1, 1.0, 1.0), (2.0, 0.35, 1.6), (3.0, 0.18, 2.4), (4.16, 0.12, 3.2), (5.43, 0.06, 4.0))):
    t = np.arange(int(dur * RATE)) / RATE
    out = np.zeros_like(t)
    for ratio, amp, dk in partials:
        f = freq * ratio
        if f > RATE / 2.2: continue
        out += amp * np.sin(2 * np.pi * f * t + 0.3 * np.sin(2 * np.pi * 5.1 * t)) * np.exp(-t * 3.2 * dk)
    att = np.minimum(1, t / 0.003)
    return out * att

def reverb(x, seconds=1.6, mix=0.35, seed=7):
    rng = np.random.default_rng(seed)
    n = int(seconds * RATE)
    t = np.arange(n) / RATE
    ir = rng.standard_normal(n) * np.exp(-t * 6.0 / seconds)
    ir[:int(0.012 * RATE)] = 0
    # darken the tail a bit
    ir = np.convolve(ir, np.ones(4) / 4, 'same')
    ir /= np.sqrt(np.sum(ir ** 2))
    L = len(x) + n
    N = 1 << int(np.ceil(np.log2(L)))
    wet = np.fft.irfft(np.fft.rfft(x, N) * np.fft.rfft(ir, N), N)[:L]
    dry = np.concatenate([x, np.zeros(n)])
    return dry * (1 - mix) + wet * mix * 1.2

def note(n):  # MIDI note -> Hz
    return 440.0 * 2 ** ((n - 69) / 12)

def lowpass(x, cutoff):
    a = np.exp(-2 * np.pi * cutoff / RATE)
    y = np.zeros_like(x); s = 0.0
    for i, v in enumerate(x):
        s = (1 - a) * v + a * s; y[i] = s
    return y

def normalize(x, peak=0.92):
    return x * (peak / (np.max(np.abs(x)) + 1e-9))

# star ping: one bright bell at A5, replayed at other pitches by the SPU
PING_BASE = 880.0
ping = reverb(bell(PING_BASE, 0.9), 0.7, 0.25)[:int(1.1 * RATE)]
ping *= np.minimum(1, (len(ping) - np.arange(len(ping))) / (0.05 * RATE))
ping = normalize(ping, 0.85)

# reveal: rising swell -> sub drop + shimmering D add9 chord + sparkle arpeggio
dur = 3.4
t = np.arange(int(dur * RATE)) / RATE
HIT = 0.75
rng = np.random.default_rng(3)
swell_env = np.where(t < HIT, (t / HIT) ** 3, 0)
noise = rng.standard_normal(len(t))
# sweep: crude time-varying lowpass on noise
sweep = np.zeros_like(t); s = 0.0
for i in range(len(t)):
    fc = 300 + 5000 * min(1, t[i] / HIT) ** 2
    a = np.exp(-2 * np.pi * fc / RATE)
    s = (1 - a) * noise[i] + a * s; sweep[i] = s
gliss_f = 220 * 2 ** (np.minimum(t, HIT) / HIT * 2)
gliss = np.sin(2 * np.pi * np.cumsum(gliss_f) / RATE) * swell_env * 0.25
swell = sweep * swell_env * 1.4 + gliss
th = np.maximum(0, t - HIT)
on = (t >= HIT).astype(np.float64)
boom_f = 45 + 70 * np.exp(-th * 9)
boom = np.sin(2 * np.pi * np.cumsum(boom_f) / RATE) * np.exp(-th * 2.6) * on * 0.9
chord = np.zeros_like(t)
for n_, amp in ((50, 0.5), (57, 0.45), (62, 0.42), (66, 0.38), (69, 0.34), (76, 0.26)):
    f = note(n_)
    for h, ha in ((1, 1.0), (2, 0.45), (3, 0.22), (4, 0.1)):
        for det in (-0.004, 0.004):
            chord += amp * ha * np.sin(2 * np.pi * f * h * (1 + det) * th) * 0.5
chord *= np.exp(-th * 0.9) * np.minimum(1, th / 0.01) * on * 0.35
spark = np.zeros_like(t)
for k, n_ in enumerate((86, 90, 93, 98, 102)):
    st = int((HIT + 0.06 + k * 0.085) * RATE)
    b = bell(note(n_), 0.8) * 0.28
    spark[st:st + len(b)] += b[:len(t) - st]
reveal = swell + boom + lowpass(chord, 5000) + spark
reveal = reverb(reveal, 2.2, 0.4)[:int(4.0 * RATE)]
reveal *= np.minimum(1, (len(reveal) - np.arange(len(reveal))) / (0.4 * RATE))
reveal = normalize(reveal, 1.0)
# glue + loudness: gentle saturation so the hit lands harder than the chimes
reveal = np.tanh(reveal * 2.6) / np.tanh(2.6)
reveal = normalize(reveal, 0.95)

def write_wav(path, x):
    with wave.open(path, 'wb') as w:
        w.setnchannels(1); w.setsampwidth(2); w.setframerate(RATE)
        w.writeframes((np.clip(x, -1, 1) * 32767).astype('<i2').tobytes())
write_wav(os.path.join(PREV, 'ping.wav'), ping)
write_wav(os.path.join(PREV, 'reveal.wav'), reveal)

# PS-ADPCM encoder
FILT = [(0, 0), (60, 0), (115, -52), (98, -55), (122, -60)]
def adpcm_encode(x):
    pcm = np.clip(np.round(x * 32767), -32768, 32767).astype(np.int64)
    pad = (-len(pcm)) % 28
    pcm = np.concatenate([pcm, np.zeros(pad, np.int64)])
    out = bytearray(b'\x00' * 16)  # leading silent block
    s1 = s2 = 0
    nblk = len(pcm) // 28
    for b in range(nblk):
        blk = pcm[b * 28:(b + 1) * 28]
        best = None
        for fi, (k1, k2) in enumerate(FILT):
            for shift in range(12, -1, -1):
                p1, p2 = s1, s2
                err = 0; nib = []
                ok = True
                for v in blk:
                    pred = (p1 * k1 + p2 * k2 + 32) >> 6
                    r = int(v) - pred
                    q = int(np.floor(r / (1 << shift) + 0.5)) if shift < 12 else 0
                    q = max(-8, min(7, q))
                    d = ((q << 12) >> (12 - shift)) if True else 0
                    d = (q << shift) if shift <= 12 else 0
                    rec = max(-32768, min(32767, d + pred))
                    err += (int(v) - rec) ** 2
                    p2, p1 = p1, rec
                    nib.append(q & 15)
                if best is None or err < best[0]:
                    best = (err, fi, 12 - shift, nib, p1, p2)
        _, fi, sh, nib, s1, s2 = best
        flags = 0
        if b == 0: flags |= 0x04
        if b == nblk - 1: flags |= 0x01  # loop end without repeat -> voice stops
        hdr = bytes([(fi << 4) | sh, flags])
        body = bytes((nib[i] | (nib[i + 1] << 4)) for i in range(0, 28, 2))
        out += hdr + body
    return bytes(out)

def adpcm_decode(data):
    s1 = s2 = 0; out = []
    for o in range(0, len(data), 16):
        sh = data[o] & 15; fi = data[o] >> 4; k1, k2 = FILT[fi]
        for i in range(28):
            byte = data[o + 2 + i // 2]; n = (byte >> ((i & 1) * 4)) & 15
            if n >= 8: n -= 16
            d = (n << 12) >> sh
            v = max(-32768, min(32767, d + ((s1 * k1 + s2 * k2 + 32) >> 6)))
            s2, s1 = s1, v; out.append(v)
    return np.array(out) / 32768

ping_adpcm = adpcm_encode(ping)
reveal_adpcm = adpcm_encode(reveal)
write_wav(os.path.join(PREV, 'ping_decoded.wav'), adpcm_decode(ping_adpcm))
write_wav(os.path.join(PREV, 'reveal_decoded.wav'), adpcm_decode(reveal_adpcm))
print('ping adpcm', len(ping_adpcm), 'reveal adpcm', len(reveal_adpcm))

# ----------------------------------------------------------------------------- emit C
def carray(name, data, ctype='uint8_t', per=16, fmt='0x%02x'):
    lines = [f'const {ctype} {name}[{len(data)}] __attribute__((aligned(4))) = {{']
    for i in range(0, len(data), per):
        lines.append('    ' + ', '.join(fmt % v for v in data[i:i + per]) + ',')
    lines.append('};')
    return '\n'.join(lines)

pix = atlas.halfwords().reshape(-1).tobytes()
with open(os.path.join(HERE, 'assets.c'), 'w') as f:
    f.write('/* Generated by gen_assets.py - do not edit. */\n#include "orionshell/assets.h"\n\n')
    f.write(carray('g_atlasPixels', pix) + '\n\n')
    f.write(carray('g_clut', clut, 'uint16_t', 8, '0x%04x') + '\n\n')
    f.write(carray('g_pingAdpcm', ping_adpcm + b'\x00' * ((-len(ping_adpcm)) % 64)) + '\n\n')
    f.write(carray('g_sin256', [int(round(np.sin(2*np.pi*i/256)*127)) for i in range(256)], 'int8_t', 16, '%d') + '\n\n')
    f.write(carray('g_revealAdpcm', reveal_adpcm + b'\x00' * ((-len(reveal_adpcm)) % 64)) + '\n')
with open(os.path.join(HERE, 'assets.h'), 'w') as f:
    f.write('/* Generated by gen_assets.py - do not edit. */\n#pragma once\n#include <stdint.h>\n\n')
    f.write(f'#define ATLAS_W {atlas.w}\n#define ATLAS_H {atlas.h}\n')
    f.write(f'#define PING_RATE {RATE}\n#define PING_BASE_HZ {int(PING_BASE)}\n')
    f.write(f'#define PING_SIZE {len(ping_adpcm) + ((-len(ping_adpcm)) % 64)}\n')
    f.write(f'#define REVEAL_SIZE {len(reveal_adpcm) + ((-len(reveal_adpcm)) % 64)}\n')
    f.write(f'#define REVEAL_HIT_MS {int(HIT * 1000)}\n')
    for k, (x, y, w, h) in atlas.rects.items():
        K = k.upper()
        f.write(f'#define TEX_{K}_U {x}\n#define TEX_{K}_V {y}\n#define TEX_{K}_W {w}\n#define TEX_{K}_H {h}\n')
    f.write('\nextern const uint8_t g_atlasPixels[];\nextern const uint16_t g_clut[16];\n')
    f.write('extern const int8_t g_sin256[256];\n')
    f.write('extern const uint8_t g_pingAdpcm[];\nextern const uint8_t g_revealAdpcm[];\n')
print('done')
