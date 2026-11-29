#!/bin/sh
# Build the GBA test cart. Emulators (mGBA) skip any BIOS when a cartridge has
# no valid header logo, so the logo is copied from a GBA ROM you supply:
#   ./mkcart.sh some-game-or-homebrew.gba
# (The logo isn't stored in this repository.)
set -e
cd "$(dirname "$0")"
clang --target=armv4t-none-eabi -mcpu=arm7tdmi -c testcart.s -o t.o
ld.lld -Ttext=0x08000000 t.o -o t.elf
llvm-objcopy -O binary -j .text t.elf testcart.gba
rm -f t.o t.elf
python3 - "$1" <<'PY'
import sys
d = bytearray(open('testcart.gba', 'rb').read().ljust(512 * 1024, b'\xff'))
d[4:0xA0] = open(sys.argv[1], 'rb').read()[4:0xA0]
d[0xA0:0xAC] = b'ORIONTEST\0\0\0'; d[0xAC:0xB0] = b'OTST'; d[0xB0:0xB2] = b'01'; d[0xB2] = 0x96
d[0xB3:0xBD] = bytes(10)
chk = 0
for b in d[0xA0:0xBD]: chk = (chk - b) & 0xFF
d[0xBD] = (chk - 0x19) & 0xFF
open('testcart.gba', 'wb').write(d)
PY
ls -l testcart.gba
