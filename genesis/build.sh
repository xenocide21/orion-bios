#!/bin/bash
# Build Orion-CD-Bios (orion-cd-bios.bin, exactly 131072 bytes).
#
#   ./build.sh            normal build
#   TMSS=1 ./build.sh     also put the TMSS unlock words in (see README: owner decision)
#
# Needs GNU binutils for m68k (Debian/Ubuntu: binutils-m68k-linux-gnu) and
# Python 3 with numpy and Pillow. Set CROSS=... to use another binutils prefix.
set -e
cd "$(dirname "$0")"
CROSS=${CROSS:-m68k-linux-gnu-}
TMSS=${TMSS:-0}
OUT=orion-cd-bios.bin
ASFLAGS="-m68000 --register-prefix-optional -I src -I build --defsym TMSS=$TMSS"

python3 gen_assets.py
mkdir -p build
${CROSS}as $ASFLAGS -o build/sub.o src/sub.s
${CROSS}as -m68000 -o build/brm.o src/brm_gen.s
${CROSS}ld --no-warn-rwx-segments -T src/sub.ld -o build/sub.elf build/sub.o build/brm.o
${CROSS}objcopy -O binary build/sub.elf build/sub.bin
${CROSS}as $ASFLAGS -o build/main.o src/main.s
${CROSS}as -m68000 -o build/vdpgfx.o src/vdpgfx_gen.s
${CROSS}ld --no-warn-rwx-segments -T src/main.ld -o build/main.elf build/main.o build/vdpgfx.o
${CROSS}objcopy -O binary build/main.elf build/main.bin
python3 - build/main.bin "$OUT" <<'PY'
import sys
data = open(sys.argv[1], 'rb').read()
assert len(data) <= 131072, len(data)
open(sys.argv[2], 'wb').write(data + b'\xff' * (131072 - len(data)))
print('code+data %d bytes, padded with $FF' % len(data))
PY
SIZE=$(stat -c %s "$OUT")
[ "$SIZE" -eq 131072 ] || { echo "error: $OUT is $SIZE bytes, expected 131072"; exit 1; }
echo "sub program: $(stat -c %s build/sub.bin) bytes (PRG-RAM \$0000), bss ends at $(${CROSS}nm build/sub.elf | awk '/ _bss_end$/{print "$"$1}')"
echo "built $OUT"
echo "size   $SIZE bytes"
echo "sha256 $(sha256sum "$OUT" | cut -d' ' -f1)"
