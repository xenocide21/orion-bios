#!/usr/bin/env python3
"""mkpreview.py prefix out.mp4 : gbharness .rgba/.wav -> 4x MP4 (DC removed from audio)."""
import sys, wave, subprocess, numpy as np
from scipy.signal import lfilter
p, out = sys.argv[1], sys.argv[2]
w = wave.open(p + '.wav'); sr = w.getframerate()
a = np.frombuffer(w.readframes(w.getnframes()), np.int16).reshape(-1, 2).astype(float)
y = lfilter([1, -1], [1, -0.999], a, axis=0)
y = np.clip(y * 1.5, -32767, 32767).astype(np.int16)
o = wave.open(p + '_hp.wav', 'wb'); o.setnchannels(2); o.setsampwidth(2); o.setframerate(sr); o.writeframes(y.tobytes()); o.close()
subprocess.check_call(['ffmpeg', '-loglevel', 'error', '-y', '-f', 'rawvideo', '-pix_fmt', 'rgba', '-s', '160x144',
    '-framerate', '59.7275', '-i', p + '.rgba', '-i', p + '_hp.wav', '-vf', 'scale=640:576:flags=neighbor,format=yuv420p',
    '-c:v', 'libx264', '-crf', '18', '-preset', 'veryfast', '-c:a', 'aac', '-b:a', '160k', '-shortest', out])
