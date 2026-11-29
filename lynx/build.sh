#!/bin/sh
# Build the Orion Lynx boot ROM (512 bytes). Needs wla-65c02/wlalink from WLA-DX.
set -e
cd "$(dirname "$0")"
# WLA-DX binaries: on your PATH, or set WLA=/path/to/wla-dx/binaries
WLA_BIN=${WLA:+$WLA/}
${WLA_BIN}wla-65c02 -o lynx.o orion-lynx.s
printf "[objects]\nlynx.o\n" > lynx.link
${WLA_BIN}wlalink -S lynx.link orion-lynx-boot.img
rm -f lynx.o lynx.link
python3 -c "
d = open('orion-lynx-boot.img', 'rb').read()
assert len(d) == 512
assert d[0x1F8:0x1FA] == b'\0\0', '\$FFF8-\$FFF9 are not ROM (reserved, MAPCTL)'
print('orion-lynx-boot.img: 512 bytes, last code/data byte at \$%04X' % (0xFE00 + len(d[:0x1F8].rstrip(b'\0')) - 1))"
