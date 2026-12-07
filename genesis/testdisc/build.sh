#!/bin/bash
# Build the Orion-CD-Bios test disc (orion-testdisc.iso + .cue). Needs m68k binutils and Python 3.
set -e
cd "$(dirname "$0")"
CROSS=${CROSS:-m68k-linux-gnu-}
ASFLAGS="-m68000 --register-prefix-optional -I ../src"
mkdir -p build
${CROSS}as $ASFLAGS -o build/ip.o ip.s
${CROSS}ld --no-warn-rwx-segments -T ip.ld -o build/ip.elf build/ip.o
${CROSS}objcopy -O binary build/ip.elf build/ip.bin
${CROSS}as $ASFLAGS -o build/sp.o sp.s
${CROSS}ld --no-warn-rwx-segments -T sp.ld -o build/sp.elf build/sp.o
${CROSS}objcopy -O binary build/sp.elf build/sp.bin
python3 mkdisc.py build/ip.bin build/sp.bin orion-testdisc.iso
