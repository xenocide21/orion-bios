#!/bin/bash
# Regenerate the committed assembly for the C parts (needs m68k-linux-gnu-gcc):
#   src/brm.c    -> src/brm_gen.s     (sub CPU, backup RAM)
#   src/vdpgfx.c -> src/vdpgfx_gen.s  (main CPU, graphics calls; runs from ROM)
# ./build.sh only needs binutils.
set -e
cd "$(dirname "$0")"
CROSS=${CROSS:-m68k-linux-gnu-}
for n in brm vdpgfx; do
  ${CROSS}gcc -m68000 -Os -ffreestanding -fno-builtin -fno-tree-loop-distribute-patterns \
    -fomit-frame-pointer -fno-pic -fno-asynchronous-unwind-tables -fno-common -fno-ident \
    -S -o src/${n}_gen.s src/${n}.c
  sed -i "1i | Generated from src/${n}.c by gen_brm.sh. Do not edit; edit ${n}.c and regenerate." src/${n}_gen.s
  grep -q -E '(jsr|jbsr|bsr)[^,]*__' src/${n}_gen.s && { echo "error: ${n}_gen.s calls libgcc"; exit 1; } || true
  grep -q '^\s*\.data' src/${n}_gen.s && { echo "error: ${n}.c must not use initialized writable data"; exit 1; } || true
  if [ $n = vdpgfx ]; then   # main CPU code runs from ROM: no RAM variables at all
    grep -q -E '^\s*\.(bss|section\s+\.bss)|\.(l?comm)\b' src/${n}_gen.s && { echo "error: vdpgfx.c must not use static variables"; exit 1; } || true
  fi
  echo "wrote src/${n}_gen.s"
done
