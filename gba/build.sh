#!/bin/sh
# Build the Orion GBA BIOS (16 KB). Needs clang, ld.lld, llvm-objcopy, python3 + numpy + Pillow.
set -e
cd "$(dirname "$0")"
python3 gen_gba.py
T="--target=armv4t-none-eabi -mcpu=arm7tdmi -marm"
(cd cult && clang $T -c entrypoint.s -o entrypoint.o)
clang $T -Os -ffreestanding -fno-builtin -nostdlib -fomit-frame-pointer -fno-exceptions \
      -fno-unwind-tables -fno-asynchronous-unwind-tables -Wall -c orion_boot.c -o orion_boot.o
ld.lld -T bios.ld cult/entrypoint.o orion_boot.o -o orion-gba-bios.elf
llvm-objcopy -O binary orion-gba-bios.elf orion-gba-bios.bin
python3 -c "
import sys; d=open('orion-gba-bios.bin','rb').read(); print('used', len(d), 'of 16384')
open('orion-gba-bios.bin','wb').write(d.ljust(16384, b'\0'))"
rm -f cult/entrypoint.o orion_boot.o
