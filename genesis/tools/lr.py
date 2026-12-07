#!/usr/bin/env python3
"""Tiny headless libretro frontend: boot a Mega CD core with a given boot ROM, dump frames + audio.

Adapted from ps1/tools/lr.py. The boot ROM is copied under every file name
Genesis Plus GX and PicoDrive look for (US, EU and JP).

usage: lr.py CORE.so BIOS.bin OUTDIR [--content FILE] [--frames N] [--shots 30,60,...]
"""
import ctypes as C, sys, os, struct, wave, argparse, shutil, tempfile
from PIL import Image

ap = argparse.ArgumentParser()
ap.add_argument('core'); ap.add_argument('bios'); ap.add_argument('out')
ap.add_argument('--content'); ap.add_argument('--frames', type=int, default=600)
ap.add_argument('--shots', default='')
ap.add_argument('--ramdump')
ap.add_argument('--trace')
ap.add_argument('--watchdog', type=float, default=0)
ap.add_argument('--every', type=int, default=0)
ap.add_argument('--log', action='store_true')
ap.add_argument('--opt', action='append', default=[])
ap.add_argument('--press', action='append', default=[], help='FROM-TO:ID, libretro joypad id held on port 0 (START=3, A=8, B=0, C=1)')
a = ap.parse_args()
os.makedirs(a.out, exist_ok=True)

sysdir = tempfile.mkdtemp(prefix='lrsys')
for n in ['bios_CD_U.bin', 'bios_CD_E.bin', 'bios_CD_J.bin', 'us_scd2_9306.bin', 'eu_mcd2_9306.bin', 'jp_mcd2_921222.bin']:
    shutil.copy(a.bios, os.path.join(sysdir, n))
savedir = tempfile.mkdtemp(prefix='lrsave')
core = C.CDLL(os.path.abspath(a.core))

ENV = C.CFUNCTYPE(C.c_bool, C.c_uint, C.c_void_p)
VID = C.CFUNCTYPE(None, C.c_void_p, C.c_uint, C.c_uint, C.c_size_t)
AUD = C.CFUNCTYPE(None, C.c_int16, C.c_int16)
AUDB = C.CFUNCTYPE(C.c_size_t, C.POINTER(C.c_int16), C.c_size_t)
POLL = C.CFUNCTYPE(None)
STATE = C.CFUNCTYPE(C.c_int16, C.c_uint, C.c_uint, C.c_uint, C.c_uint)
LOGP = C.CFUNCTYPE(None, C.c_int, C.c_char_p)

class Var(C.Structure): _fields_ = [('key', C.c_char_p), ('value', C.c_char_p)]
class GameInfo(C.Structure): _fields_ = [('path', C.c_char_p), ('data', C.c_void_p), ('size', C.c_size_t), ('meta', C.c_char_p)]
class Timing(C.Structure): _fields_ = [('fps', C.c_double), ('sample_rate', C.c_double)]
class Geom(C.Structure): _fields_ = [('bw', C.c_uint), ('bh', C.c_uint), ('mw', C.c_uint), ('mh', C.c_uint), ('ar', C.c_float)]
class AV(C.Structure): _fields_ = [('geometry', Geom), ('timing', Timing)]
class LogCB(C.Structure): _fields_ = [('log', LogP := C.c_void_p)]

pixfmt = [1]  # 0=0RGB1555 1=XRGB8888 2=RGB565
OPTS = {
    b'genesis_plus_gx_bios': b'enabled',
}
keep = []
for o in a.opt:
    k, v = o.split('=', 1); OPTS[k.encode()] = v.encode()
sysb = sysdir.encode(); saveb = savedir.encode()

def logfn(level, msg):
    if a.log: sys.stderr.write('[core] ' + msg.decode(errors='replace'))
# variadic printf-style log: we only print the format string (good enough)
LOGFN = LOGP(logfn); keep.append(LOGFN)
logstruct = (C.c_void_p * 1)(C.cast(LOGFN, C.c_void_p))

def env(cmd, data):
    cmd &= 0xffff
    if cmd in (9, 31):  # SYSTEM_DIRECTORY, SAVE_DIRECTORY
        C.cast(data, C.POINTER(C.c_char_p))[0] = sysb if cmd == 9 else saveb; return True
    if cmd == 10:
        pixfmt[0] = C.cast(data, C.POINTER(C.c_int))[0]; return True
    if cmd == 15:  # GET_VARIABLE
        v = C.cast(data, C.POINTER(Var))[0]
        if v.key in OPTS:
            C.cast(data, C.POINTER(Var))[0].value = OPTS[v.key]; return True
        C.cast(data, C.POINTER(Var))[0].value = None  # unknown option: core default
        return False
    if cmd == 18:  # SET_SUPPORT_NO_GAME
        return True
    if cmd == 3:  # GET_CAN_DUPE
        C.cast(data, C.POINTER(C.c_bool))[0] = True; return True
    if cmd == 17:  # VARIABLE_UPDATE
        C.cast(data, C.POINTER(C.c_bool))[0] = False; return True
    if cmd == 52:  # GET_CORE_OPTIONS_VERSION
        C.cast(data, C.POINTER(C.c_uint))[0] = 0; return True
    return False

last = [None]
def vid(data, w, h, pitch):
    if not data: return
    buf = C.string_at(data, pitch * h)
    if pixfmt[0] == 1:
        im = Image.frombuffer('RGBA', (w, h), buf, 'raw', 'BGRA', pitch, 1).convert('RGB')
    elif pixfmt[0] == 2:
        im = Image.frombuffer('RGB', (w, h), buf, 'raw', 'BGR;16', pitch, 1)
    else:
        im = Image.frombuffer('RGB', (w, h), buf, 'raw', 'BGR;15', pitch, 1)
    last[0] = im
audio = bytearray()
def aud(l, r): audio.extend(struct.pack('<hh', l, r))
def audb(p, n): audio.extend(C.string_at(p, n * 4)); return n
pressed = set()
def state(port, dev, idx, id_): return 1 if (port == 0 and id_ in pressed) else 0
cbs = [ENV(env), VID(vid), AUD(aud), AUDB(audb), POLL(lambda: None), STATE(state)]
keep += cbs
core.retro_set_environment(cbs[0]); core.retro_set_video_refresh(cbs[1])
core.retro_set_audio_sample(cbs[2]); core.retro_set_audio_sample_batch(cbs[3])
core.retro_set_input_poll(cbs[4]); core.retro_set_input_state(cbs[5])
core.retro_init()
gi = None
if a.content:
    p = os.path.abspath(a.content).encode(); keep.append(p)
    gi = GameInfo(p, None, 0, None)
import threading
if a.watchdog and a.trace:
    def wd():
        core.retro_trace_dump(a.trace.encode()); print('watchdog fired'); sys.stdout.flush(); os._exit(3)
    threading.Timer(a.watchdog, wd).start()
ok = core.retro_load_game(C.byref(gi) if gi else None)
print('load_game', bool(ok))
av = AV(); core.retro_get_system_av_info(C.byref(av))
print('fps %.3f rate %.0f' % (av.timing.fps, av.timing.sample_rate))
shots = set(int(x) for x in a.shots.split(',') if x)
presses = []
for spec in a.press:
    r, i = spec.split(':'); lo, hi = r.split('-'); presses.append((int(lo), int(hi), int(i)))
for f in range(1, a.frames + 1):
    pressed.clear(); pressed.update(i for lo, hi, i in presses if lo <= f <= hi)
    core.retro_run()
    if (f in shots or (a.every and f % a.every == 0)) and last[0] is not None:
        last[0].save(os.path.join(a.out, 'f%05d.png' % f))
if a.trace:
    core.retro_trace_dump(a.trace.encode())
if a.ramdump:
    core.retro_get_memory_data.restype = C.c_void_p; core.retro_get_memory_size.restype = C.c_size_t
    p = core.retro_get_memory_data(2); n = core.retro_get_memory_size(2)
    open(a.ramdump, 'wb').write(C.string_at(p, n)); print('ram', n)
if last[0] is not None: last[0].save(os.path.join(a.out, 'last.png'))
with wave.open(os.path.join(a.out, 'audio.wav'), 'wb') as w:
    w.setnchannels(2); w.setsampwidth(2); w.setframerate(int(av.timing.sample_rate) or 44100); w.writeframes(bytes(audio))
peak = max((abs(x) for x in struct.unpack('<%dh' % (len(audio) // 2), bytes(audio))), default=0)
print('frames', a.frames, 'audio samples', len(audio) // 4, 'peak', peak)
os._exit(0)
