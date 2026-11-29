#!/bin/bash
# Build the Orion PS1 BIOS (OpenBIOS + Orion boot shell).
#
#   ./build.sh /path/to/pcsx-redux [rom|cart]
#
# Needs: clang + ld.lld + llvm-objcopy/llvm-ar (LLVM 18 tested), python3 with numpy + Pillow,
# and a pcsx-redux checkout whose src/mips submodule (pcsx-redux/nugget) is at
# 6f0951cf90e6b84a098b0eca4ff16f7b1dc8a8a8.
set -e
HERE="$(cd "$(dirname "$0")" && pwd)"
REDUX="${1:?usage: build.sh /path/to/pcsx-redux [rom|cart]}"
BOOT="${2:-rom}"
MIPS="$REDUX/src/mips"
export PATH="$HERE/toolchain/bin:$PATH"

if ! grep -q 'mips1fix\|LOADADDR(.data)' "$MIPS/openbios/psx-bios.ld" 2>/dev/null; then
    git -C "$MIPS" apply "$HERE/patches/openbios-clang-lld.patch"
fi
rm -rf "$MIPS/orionshell"
cp -r "$HERE/orionshell" "$MIPS/orionshell"

make -C "$MIPS/orionshell" -j"$(nproc)" shell_data.o
find "$MIPS/openbios" -name '*.o' -delete
rm -f "$MIPS/openbios/openbios.elf" "$MIPS/openbios/openbios.bin"
make -C "$MIPS/openbios" OPENBIOS_SHELL=orionshell BOOT="$BOOT" LDFLAGS_Release=-Os -j"$(nproc)"
python3 "$HERE/tools/hazards.py" "$MIPS/openbios/openbios.elf" "$MIPS/orionshell/shell.elf" | tail -1
OUT="$HERE/orion-bios.bin"; [ "$BOOT" = cart ] && OUT="$HERE/orion-bios-cart.bin"
cp "$MIPS/openbios/openbios.bin" "$OUT"
echo "built $OUT"
