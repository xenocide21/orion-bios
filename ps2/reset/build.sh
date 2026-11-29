#!/bin/sh
# Builds reset.bin (shared EE/IOP reset code at 0xBFC00000).
set -e
cd "$(dirname "$0")"
IOPCC=${IOPCC:-mipsel-none-elf-gcc}
${IOPCC} -march=r3000 -mno-abicalls -fno-pic -G0 -Os -ffreestanding -nostdlib -Wall \
	-T reset.ld start.S reset.c -o reset.elf
${IOPCC%gcc}objcopy -O binary reset.elf reset.bin
