#!/usr/bin/env python3
"""Scan ELF code sections for instructions an R3000A (MIPS I) cannot execute."""
import subprocess, sys, re
bad = re.compile(r'\t(teq|tne|tge|tgeu|tlt|tltu|teqi|tnei|tgei|tlti|ll|sc|sync|beql|bnel|blezl|bgtzl|bltzl|bgezl|bltzall|bgezall|movn|movz|mul|madd|msub|clz|clo|ldc1|sdc1|lwc1|swc1|pref|eret|ssnop|ehb)\b')
total = 0
for f in sys.argv[1:]:
    out = subprocess.run(['llvm-objdump', '-d', '--no-show-raw-insn', f], capture_output=True, text=True).stdout
    for line in out.splitlines():
        if bad.search(line):
            total += 1
            if total < 30: print(f, line.strip())
print('non-MIPS-I instructions:', total)
sys.exit(1 if total else 0)
