#!/usr/bin/env python3
"""Find R3000 load-delay and HI/LO hazards in an ELF's code (straight-line only).

- the instruction right after a load must not read the loaded register
- mfhi/mflo must be followed by 2 instructions before mult/div/mthi/mtlo
"""
import subprocess, sys, re

LOADS = {'lb', 'lbu', 'lh', 'lhu', 'lw', 'mfc0', 'mfc2', 'cfc2'}
REG = re.compile(r'\$(\w+)')

def regs_read(mn, ops):
    if not ops: return set()
    r = REG.findall(ops)
    if mn in ('sw', 'sh', 'sb', 'swl', 'swr'):
        return set(r)                       # value + base
    if mn in ('lb', 'lbu', 'lh', 'lhu', 'lw', 'lwl', 'lwr'):
        return set(r[1:]) | ({r[0]} if mn in ('lwl', 'lwr') else set())
    if mn in ('j', 'jal', 'b', 'lui', 'mfhi', 'mflo', 'mfc0', 'nop'):
        return set()
    if mn in ('jr', 'jalr', 'mthi', 'mtlo', 'mtc0', 'mtc2', 'ctc2'):
        return set(r[:1]) if mn not in ('jalr',) else set(r[-1:])
    if mn in ('beq', 'bne'): return set(r[:2])
    if mn in ('blez', 'bgtz', 'bltz', 'bgez', 'bltzal', 'bgezal', 'beqz', 'bnez'): return set(r[:1])
    if mn in ('mult', 'multu', 'div', 'divu'): return set(r[-2:])
    return set(r[1:])  # ALU: dest first

def main():
    total = 0
    for f in sys.argv[1:]:
        out = subprocess.run(['llvm-objdump', '-d', '--no-show-raw-insn', f], capture_output=True, text=True).stdout
        prev = None; prev2 = None; func = '?'
        for line in out.splitlines():
            m = re.match(r'^([0-9a-f]+) <(.+)>:', line)
            if m: func = m.group(2); prev = prev2 = None; continue
            if line.strip() == '...':  # objdump folds runs of zero words (nops)
                prev2 = prev = ('', 'nop', ''); continue
            m = re.match(r'^\s*([0-9a-f]+):\s+(\S+)\s*([^<]*)', line)
            if not m: continue
            addr, mn, ops = m.group(1), m.group(2), m.group(3).strip()
            if prev and prev[1] in LOADS:
                dst = REG.findall(prev[2])
                dst = dst[0] if prev[1] not in ('mfc0', 'mfc2', 'cfc2') else (dst[0] if dst else None)
                if dst and dst not in ('zero',) and dst in regs_read(mn, ops):
                    total += 1
                    if total <= 40: print(f'{f}: {func}: {prev[0]} {prev[1]} {prev[2]}  ->  {addr} {mn} {ops}')
            for p in (prev, prev2):
                if p and p[1] in ('mfhi', 'mflo') and mn in ('mult', 'multu', 'div', 'divu', 'mthi', 'mtlo'):
                    total += 1
                    if total <= 40: print(f'{f}: {func}: HI/LO {p[0]} {p[1]} -> {addr} {mn} {ops}')
            prev2 = prev; prev = (addr, mn, ops)
    print('hazards:', total)

main()
