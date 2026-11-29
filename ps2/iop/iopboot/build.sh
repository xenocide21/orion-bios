#!/bin/sh
set -e
cd "$(dirname "$0")"
CC=${IOPCC:-mipsel-none-elf-gcc}
$CC -march=r3000 -msoft-float -mno-abicalls -fno-pic -G0 -Os -ffreestanding -nostdlib -fno-builtin -Wall \
	-Wl,--no-warn-rwx-segments -T iopboot.ld start.S iopboot.c -o iopboot.elf
${CC%gcc}objcopy -O binary iopboot.elf iopboot.bin
