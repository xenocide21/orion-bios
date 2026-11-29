#!/bin/sh
# Build the DMG and CGB test carts and the native test harness.
# The harness needs the Orion fork of binjgb with emulator-patch/ applied:
#   BINJGB=/path/to/binjgb/src ./build.sh
set -e
cd "$(dirname "$0")"
WLA_BIN=${WLA:+$WLA/}
for v in DMG CGB; do
  f=""; [ $v = CGB ] && f="-DCGB"
  ${WLA_BIN}wla-gb $f -o t$v.o testcart.s
  printf "[objects]\nt$v.o\n" > l$v
  ${WLA_BIN}wlalink l$v testcart_$v.gb
  rm -f t$v.o l$v
done
if [ -n "$BINJGB" ]; then
  gcc -O2 -w -I"$BINJGB" -o gbharness gbharness.c "$BINJGB/common.c" "$BINJGB/memory.c" "$BINJGB/joypad.c"
  echo "run: ./gbharness testcart_DMG.gb ../orion-dmg-boot.bin - 280 dmg"
  echo "     ./gbharness testcart_CGB.gb - ../orion-gbc-boot.bin 280 gbc"
fi
