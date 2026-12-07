#!/bin/bash
# Regenerate src/brm_gen.s from src/brm.c (needs m68k-linux-gnu-gcc).
# The generated file is committed, so ./build.sh only needs binutils.
set -e
cd "$(dirname "$0")"
CROSS=${CROSS:-m68k-linux-gnu-}
${CROSS}gcc -m68000 -Os -ffreestanding -fno-builtin -fomit-frame-pointer -fno-pic \
  -fno-asynchronous-unwind-tables -fno-common -fno-ident -S -o src/brm_gen.s src/brm.c
sed -i '1i | Generated from src/brm.c by gen_brm.sh. Do not edit; edit brm.c and regenerate.' src/brm_gen.s
grep -q -E '(jsr|jbsr|bsr)[^,]*__' src/brm_gen.s && { echo "error: brm_gen.s calls libgcc"; exit 1; } || true
grep -q '^\s*\.data' src/brm_gen.s && { echo "error: brm.c must not use initialized writable data"; exit 1; } || true
echo "wrote src/brm_gen.s"
