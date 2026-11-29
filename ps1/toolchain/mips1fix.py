#!/usr/bin/env python3
"""Make LLVM MIPS assembly safe for the R3000A (MIPS I) pipeline.

GNU as inserts these NOPs automatically for -march=mips1; LLVM's integrated
assembler and its experimental MIPS-I code generator do not always:
  * load delay: the instruction right after a load (lb/lbu/lh/lhu/lw/lwl/lwr,
    mfc0/mfc2/cfc2) must not read the loaded register;
  * HI/LO: mult/div/mthi/mtlo must not start within two instructions after
    mfhi/mflo.
Compiled code is built with -mllvm -disable-mips-delay-filler, so delay slots
only hold NOPs and inserting a NOP never moves an instruction out of a slot.
For hand-written .set noreorder code, a NOP is never inserted between a branch
and its delay slot; such a case is reported instead.

usage: mips1fix.py IN.s OUT.s
"""
import re, sys

LOADS = {'lb', 'lbu', 'lh', 'lhu', 'lw', 'lwl', 'lwr', 'mfc0', 'mfc2', 'cfc2', 'ulw', 'ulh', 'ulhu'}
HILO_W = {'mult', 'multu', 'div', 'divu', 'mthi', 'mtlo'}
HILO_R = {'mfhi', 'mflo'}
BRANCHES = {'j', 'jal', 'jr', 'jalr', 'b', 'bal', 'beq', 'bne', 'blez', 'bgtz', 'bltz', 'bgez', 'bltzal', 'bgezal',
            'beqz', 'bnez', 'bge', 'bgt', 'ble', 'blt', 'bgeu', 'bgtu', 'bleu', 'bltu'}
WRITE_FIRST = {'lui', 'li', 'la', 'mfhi', 'mflo', 'mfc0', 'mfc2', 'cfc2', 'lb', 'lbu', 'lh', 'lhu', 'lw', 'ulw', 'ulh', 'ulhu'}
REG = re.compile(r'\$([a-z0-9]+)')
ALIAS = {'zero': '0', 'at': '1', 'v0': '2', 'v1': '3', 'a0': '4', 'a1': '5', 'a2': '6', 'a3': '7',
         't0': '8', 't1': '9', 't2': '10', 't3': '11', 't4': '12', 't5': '13', 't6': '14', 't7': '15',
         's0': '16', 's1': '17', 's2': '18', 's3': '19', 's4': '20', 's5': '21', 's6': '22', 's7': '23',
         't8': '24', 't9': '25', 'k0': '26', 'k1': '27', 'gp': '28', 'sp': '29', 'fp': '30', 's8': '30', 'ra': '31'}

def norm(r): return ALIAS.get(r, r)

def split_ops(ops):
    out, depth, cur = [], 0, ''
    for ch in ops:
        if ch == '(': depth += 1
        if ch == ')': depth -= 1
        if ch == ',' and depth == 0:
            out.append(cur.strip()); cur = ''
        else:
            cur += ch
    if cur.strip(): out.append(cur.strip())
    return out

def parse(line):
    """Return (mnemonic, operands-list) for an instruction line, else None."""
    code = line.split('#', 1)[0]
    code = re.sub(r'^\s*[\w.$]+:\s*', '', code)  # leading label
    code = code.strip()
    if not code or code.startswith('.'): return None
    m = re.match(r'([a-z][a-z0-9.]*)\s*(.*)$', code)
    if not m: return None
    return m.group(1), split_ops(m.group(2))

def load_dest(mn, ops):
    if mn not in LOADS or not ops: return None
    r = REG.findall(ops[0])
    if mn in ('mfc2', 'cfc2', 'mfc0'):
        return norm(r[0]) if r else None
    return norm(r[0]) if r else None

SRC_FIRST = {'sw', 'sh', 'sb', 'swl', 'swr', 'usw', 'ush', 'jr', 'jalr', 'mthi', 'mtlo', 'mtc0', 'mtc2', 'ctc2',
             'mult', 'multu', 'div', 'divu', 'teq', 'tne', 'lwl', 'lwr', 'swc2', 'lwc2'} | BRANCHES

def reads(mn, ops, reg):
    """Does this instruction read GPR `reg`?"""
    if reg == '0': return False
    for i, o in enumerate(ops):
        if reg not in [norm(x) for x in REG.findall(o)]: continue
        if '(' in o:
            if reg in [norm(x) for x in re.findall(r'\(\s*\$([a-z0-9]+)\s*\)', o)]: return True
            if i > 0: return True
            continue
        if i == 0:
            if mn in SRC_FIRST or len(ops) == 1: return True
            continue  # destination register
        if mn in ('mtc0', 'mtc2', 'ctc2', 'mfc0', 'mfc2', 'cfc2'): continue  # coprocessor register operand
        return True
    return False

def main(src, dst):
    lines = open(src).read().split('\n')
    out = []
    reorder = True     # assembler default
    hist = []          # (mnemonic, ops, out_index) of recent instructions
    added = 0
    warn = 0
    for line in lines:
        s = line.strip()
        if re.match(r'\.set\s+noreorder\b', s): reorder = False
        elif re.match(r'\.set\s+reorder\b', s): reorder = True
        p = parse(line)
        if p is None:
            # a section switch or new function ends straight-line tracking
            if re.match(r'\.(section|text|data|globl|global|ent|end|type|size)\b', s) and not s.startswith('.size'):
                pass
            out.append(line)
            continue
        mn, ops = p
        need = 0
        if hist:
            pmn, pops, _ = hist[-1]
            d = load_dest(pmn, pops)
            if d and reads(mn, ops, d) and not (pmn in ('lwl', 'lwr') and mn in ('lwl', 'lwr')):
                need = max(need, 1)
        if mn in HILO_W:
            if hist and hist[-1][0] in HILO_R: need = max(need, 2)
            elif len(hist) > 1 and hist[-2][0] in HILO_R: need = max(need, 1)
        if need:
            in_slot = (not reorder) and hist and hist[-1][0] in BRANCHES
            if in_slot:
                # current instruction is a delay slot: put the NOPs before the branch
                idx = hist[-1][2]
                for _ in range(need): out.insert(idx, '\tnop\t# mips1fix')
                hist = [(a, b, c + need if c >= idx else c) for a, b, c in hist]
                warn += 1
            else:
                for _ in range(need): out.append('\tnop\t# mips1fix')
                hist.append(('nop', [], len(out) - 1))
                if need == 2: hist.append(('nop', [], len(out) - 1))
            added += need
        out.append(line)
        hist.append((mn, ops, len(out) - 1))
        hist = hist[-4:]
    open(dst, 'w').write('\n'.join(out))
    if added and '-v' in sys.argv:
        sys.stderr.write(f'mips1fix: {src}: +{added} nops ({warn} before branches)\n')

if __name__ == '__main__':
    main(sys.argv[1], sys.argv[2])
