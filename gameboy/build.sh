#!/bin/sh
# Build the Orion Game Boy boot ROMs (needs wla-gb/wlalink from WLA-DX, python3 + numpy + Pillow).
set -e
cd "$(dirname "$0")"
# WLA-DX binaries: on your PATH, or set WLA=/path/to/wla-dx/binaries
WLA_BIN=${WLA:+$WLA/}
python3 gen_gbc.py
for n in dmg gbc; do
  ${WLA_BIN}wla-gb -o $n.o orion-$n.s
  printf "[objects]\n$n.o\n" > $n.link
  ${WLA_BIN}wlalink -S $n.link orion-$n-boot.bin
  rm -f $n.o $n.link
done
ls -l orion-dmg-boot.bin orion-gbc-boot.bin
