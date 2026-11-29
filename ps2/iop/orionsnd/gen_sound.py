#!/usr/bin/env python3
"""Render the Orion boot sound for the PS2 BIOS and encode it for the SPU2.

The sound is the same as the other Orion BIOSes (see the GBA generator in
the repo, gba/gen_gba.py, and its synth in gba/orion_boot.c): a chime for
each star, a swell, a hit as ORION lands, and a sparkle with the URL. Here
it is rendered in floating point at 48 kHz, timed to the PS2's 59.94 Hz
frames, written as a stereo WAV (for listening) and encoded into SPU2 ADPCM
with tools/spuadpcm (left channel, then right). Output: src/snd_data.c
"""
import os, sys, math, struct, subprocess, wave
import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
TOOLS = os.path.join(HERE, '..', '..', 'tools')
ENC = os.path.join(TOOLS, 'spuadpcm')
RATE = 48000
FPS = 59.94
GBA_RATE = 18157                    # the original synth's rate; its constants are in its units

STAR_FRAMES = [16, 28, 40, 52, 66, 72, 78]
SWELL, HIT, URL_AT, DONE = 104, 142, 164, 222
# star x positions on the 240-wide GBA screen, for panning (same layout everywhere)
STARS = [(9, 6), (31, 8), (31, 33), (11, 34), (16, 20), (20, 19.4), (24, 18.8)]
def star_x(i): return 120 + (STARS[i][0] - 20) * 3.0

SINE, NOISE, SWELLN = 0, 1, 2
EV = []   # frame, kind, pan 0..64, amp 0..255, hz, decay seconds (0 = hold), slide (ratio, seconds), attack seconds
def ev(f, kind, pan, amp, hz, dec, slide=None, att=0.0):
    EV.append(dict(f=f, kind=kind, pan=pan, amp=amp, hz=hz, dec=dec, slide=slide, att=att))
NOTES = [587.3, 740.0, 880.0, 1174.7, 1318.5, 1480.0, 1760.0]
for i, (f, hz) in enumerate(zip(STAR_FRAMES, NOTES)):
    pan = max(0, min(64, int(round(8 + (star_x(i) - 60) / 120 * 48))))
    ev(f, SINE, pan, 120, hz, 1.6)
    ev(f, SINE, pan, 30, hz * 2, 0.7)
    ev(f + 7, SINE, 64 - pan, 34, hz, 1.0)
swell_s = (HIT - SWELL) / FPS
ev(SWELL, SWELLN, 32, 110, 0, 0, att=swell_s)
ev(SWELL, SINE, 32, 70, 147, 0, slide=(4.0, swell_s), att=swell_s)
ev(HIT, SINE, 32, 210, 96, 0.9, slide=(0.45, 0.6))
ev(HIT, NOISE, 32, 120, 0, 0.7)
ev(HIT, SINE, 20, 80, 587.3, 2.2)
ev(HIT, SINE, 44, 70, 880.0, 2.2)
ev(HIT, SINE, 32, 55, 1174.7, 1.8)
ev(HIT, SINE, 32, 50, 293.7, 2.4)
for k, hz in enumerate([1174.7, 1480.0, 1760.0, 2349.3, 2793.8, 3520.0]):
    ev(URL_AT - 2 + k * 4, SINE, 12 if k & 1 else 52, 60 - k * 5, hz, 0.45)

length = int((DONE / FPS + 2.6) * RATE)
L = np.zeros(length); R = np.zeros(length)
rng = np.random.default_rng(0x0b10)
hit_n = int(HIT / FPS * RATE)
for e in EV:
    n0 = int(e['f'] / FPS * RATE)
    n = length - n0
    t = np.arange(n) / RATE
    # envelope: optional linear attack, then exponential decay to ~5% over 'dec' seconds
    env = np.ones(n)
    if e['att'] > 0:
        env = np.minimum(1.0, t / e['att'])
    if e['dec'] > 0:
        a = int(e['att'] * RATE)
        k = 3.0 / e['dec']
        env[a:] *= np.exp(-k * (t[a:] - t[a] if a < n else 0))
    else:                               # held voices stop at the hit
        env[max(0, hit_n - n0):] = 0
    env *= e['amp'] / 255.0
    env[env < 0.25 / 255.0] = 0
    if e['kind'] == SINE:
        if e['slide']:
            ratio, secs = e['slide']
            freq = e['hz'] * ratio ** (t / secs)
        else:
            freq = np.full(n, e['hz'])
        s = np.sin(2 * math.pi * np.cumsum(freq) / RATE)
    else:
        s = rng.uniform(-1, 1, n)
        if e['kind'] == SWELLN:         # low-pass that opens as the swell grows
            out = np.empty(n); lp = 0.0
            for i in range(n):
                if env[i] == 0 and i > hit_n - n0:
                    out[i:] = 0; break
                kk = (6 + env[i] * 255 / 4) / 128
                a = 1 - (1 - min(kk, 0.99)) ** (GBA_RATE / RATE)
                lp += (s[i] - lp) * a
                out[i] = lp
            s = out
    v = s * env
    L[n0:] += v * (64 - e['pan']) / 64
    R[n0:] += v * e['pan'] / 64
# cross-fed echo, as in the original (delays converted from its sample rate)
dl, dr = int(2310 / GBA_RATE * RATE), int(2830 / GBA_RATE * RATE)
bl, br = np.zeros(dl), np.zeros(dr)
outL, outR = np.empty(length), np.empty(length)
pl = pr = 0
for i in range(length):
    l = L[i] + bl[pl] * 0 + br[pr] * 3 / 8
    r = R[i] + bl[pl] * 3 / 8
    bl[pl] = l / 2; br[pr] = r / 2
    pl = (pl + 1) % dl; pr = (pr + 1) % dr
    outL[i], outR[i] = l, r
peak = max(np.abs(outL).max(), np.abs(outR).max())
gain = min(1.0, 0.89 / peak)
pcm = np.stack([outL, outR], 1) * gain
fade = int(0.4 * RATE)
pcm[-fade:] *= np.linspace(1, 0, fade)[:, None]
pcm = np.clip(np.round(pcm * 32767), -32768, 32767).astype('<i2')
wav = os.path.join(HERE, 'orion-boot.wav')
with wave.open(wav, 'wb') as w:
    w.setnchannels(2); w.setsampwidth(2); w.setframerate(RATE); w.writeframes(pcm.tobytes())
if not os.path.exists(ENC) or os.path.getmtime(ENC) < os.path.getmtime(ENC + '.c'):
    subprocess.run(['cc', '-O2', '-o', ENC, ENC + '.c'], check=True)
chans = []
for c in range(2):
    raw = os.path.join(HERE, 'ch%d.raw' % c)
    adp = os.path.join(HERE, 'ch%d.adp' % c)
    open(raw, 'wb').write(pcm[:, c].tobytes())
    subprocess.run([ENC, raw, adp], check=True)
    chans.append(open(adp, 'rb').read())
    os.remove(raw); os.remove(adp)
half = (len(chans[0]) + 63) & ~63          # the right channel starts 64-byte aligned
body = chans[0].ljust(half, b'\0') + chans[1].ljust(half, b'\0')
pitch = 0x1000                             # 48 kHz
# check: decode the left channel again and compare with the PCM
FIL = [(0, 0), (60, 0), (115, -52), (98, -55), (122, -60)]
def decode(b):
    out = np.empty(len(b) // 16 * 28); s1 = s2 = 0; k = 0
    for i in range(0, len(b), 16):
        sh, f = b[i] & 15, b[i] >> 4
        for j in range(28):
            nib = (b[i + 2 + j // 2] >> ((j & 1) * 4)) & 15
            v = nib - 16 if nib >= 8 else nib
            x = max(-32768, min(32767, ((v << 12) >> sh) + ((s1 * FIL[f][0] + s2 * FIL[f][1]) >> 6)))
            s2, s1 = s1, x; out[k] = x; k += 1
    return out
dec = decode(chans[0])[:len(pcm)]
snr = 10 * math.log10((pcm[:, 0].astype(float) ** 2).sum() / max(1, ((dec - pcm[:, 0]) ** 2).sum()))
assert snr > 20, snr
with open(os.path.join(HERE, 'src', 'snd_data.c'), 'w') as f:
    f.write('/* Generated by gen_sound.py - do not edit. SPU2 ADPCM, left then right. */\n')
    f.write('const unsigned int snd_pitch = 0x%x;\nconst unsigned int snd_half = %d;\n' % (pitch, half))
    f.write('const unsigned char snd_data[%d] __attribute__((aligned(64))) = {\n' % len(body))
    for i in range(0, len(body), 24):
        f.write(' ' + ','.join(str(b) for b in body[i:i + 24]) + ',\n')
    f.write('};\n')
print('sound: %.2f s, %d bytes ADPCM, gain %.2f, SNR %.1f dB' % (length / RATE, len(body), gain, snr))
