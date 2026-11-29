#!/usr/bin/env python3
"""Build the Orion FDS BIOS (orion-disksys.rom, 8192 bytes).

1. regenerate graphics and sound data
2. split disk_impl.asm into one chunk per routine
3. place chunks/data in the unused space behind the fixed-address BIOS entry
   points (the official layout leaves gaps once each entry is a JMP stub)
4. assemble with asm6f and check the result
"""
import os, re, subprocess, sys
HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, 'build')
os.makedirs(OUT, exist_ok=True)
ASM6F = os.environ.get('ASM6F', os.path.join(HERE, '..', 'asm6f', 'asm6f'))

def run(cmd):
    r = subprocess.run(cmd, cwd=HERE, capture_output=True, text=True)
    if r.returncode:
        print(r.stdout, r.stderr); sys.exit(r.returncode)
    return r.stdout

run([sys.executable, 'gen_gfx.py'])
run([sys.executable, 'gen_audio.py'])

# --- split disk_impl.asm at top-level labels (comments above a label go with it)
lines = open(os.path.join(HERE, 'disk_impl.asm')).read().split('\n')
chunks, order, cur, pending = {}, [], '_head', []
chunks[cur] = []
for ln in lines:
    m = re.match(r'^([A-Za-z_][A-Za-z0-9_]*):', ln)
    if m:
        cur = m.group(1); order.append(cur); chunks[cur] = pending; pending = []
        chunks[cur].append(ln); continue
    if ln.startswith(';') or not ln.strip():
        pending.append(ln)
    else:
        chunks[cur] += pending; pending = []; chunks[cur].append(ln)
chunks[cur] += pending

# routines that fall through into the next one must move together
GROUPS = {'LoadDataImpl': ['LoadDataImpl', 'ReadDataImpl']}

# gap (stub label it follows) -> chunks/files to place there
PLACEMENT = {
    'LoadFiles':        ['CheckDiskHeaderImpl'],
    'WriteFile':        ['LoadDataImpl'],
    'AdjustFileCount':  ['EndOfBlkWriteImpl'],
    'GetDiskInfo':      ['InfoCore'],
    'GetHardCodedPointersImpl': ['FetchInlineDeep'],
    'CheckDiskHeader':  ['EndOfBlockReadImpl'],
    'FileMatchTest':    ['ReadFileHeader'],
    'ReadData':         ['WriteCore'],
    'SaveData':         ['SaveDataImpl', 'FetchInline'],
    'WaitForDriveReady': ['FileMatchTestImpl'],
    'WriteBlockType':   ['WriteBlockTypeImpl'],
    'EndOfBlkWrite':    ['@file:audio_wave.asm'],
    'unk_EC22':         ['@file:gfx_lists.asm'],
}
moved = set()
def chunk_text(name):
    names = GROUPS.get(name, [name])
    for n in names: moved.add(n)
    return '\n'.join('\n'.join(chunks[n]) for n in names)

placed_files = {}
for stub, items in PLACEMENT.items():
    text = []
    for it in items:
        if it.startswith('@file:'):
            text.append('INCLUDE ' + it[6:])
        else:
            text.append(chunk_text(it))
    fn = 'gap_%s.asm' % stub
    open(os.path.join(OUT, fn), 'w').write('\n'.join(text) + '\n')
    placed_files[stub] = fn

rest = [chunks['_head']] + [chunks[n] for n in order if n not in moved]
open(os.path.join(OUT, 'disk_impl_rest.asm'), 'w').write('\n'.join('\n'.join(c) for c in rest) + '\n')

# --- insert gap includes after each stub's code (just before the next API entry)
def place_after(src, label, inc):
    out, state = [], 0
    for ln in src.split('\n'):
        if state == 1 and re.match(r'\s*API_ENTRYPOINT', ln):
            out.append('INCLUDE build/' + inc); state = 2
        out.append(ln)
        if state == 0 and re.match(r'^%s:' % re.escape(label), ln):
            state = 1
    assert state == 2, label
    return '\n'.join(out)

disk = open(os.path.join(HERE, 'disk.asm')).read()
main = open(os.path.join(HERE, 'orionfds.asm')).read()
for stub, fn in placed_files.items():
    if re.search(r'^%s:' % re.escape(stub), disk, re.M):
        disk = place_after(disk, stub, fn)
    else:
        main = place_after(main, stub, fn)
open(os.path.join(OUT, 'disk_placed.asm'), 'w').write(disk)
main = main.replace('INCLUDE disk.asm', 'INCLUDE build/disk_placed.asm')
main = main.replace('INCLUDE disk_impl.asm', 'INCLUDE build/disk_impl_rest.asm')
open(os.path.join(OUT, 'main.asm'), 'w').write(main)

# asm6f resolves INCLUDE relative to the current directory: assemble from HERE
r = subprocess.run([ASM6F, '-l', 'build/main.asm', 'orion-disksys.rom'], cwd=HERE, capture_output=True, text=True)
print(r.stdout.strip()[-600:], r.stderr.strip()[-1500:])
if r.returncode:
    sys.exit(1)
rom = open(os.path.join(HERE, 'orion-disksys.rom'), 'rb').read()
assert len(rom) == 8192, len(rom)
lst = open(os.path.join(HERE, 'build', 'main.lst')).read()
m = re.search(r'^(0?[0-9A-F]{4,5})\s+FREE_END:', lst, re.M)
print('ROM OK, 8192 bytes; free space left before vectors: %d bytes' % (0xFFFA - int(m.group(1), 16)))
