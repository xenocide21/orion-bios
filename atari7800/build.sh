#!/bin/bash
# Build the Orion Atari 7800 BIOS (and the test cart). Needs WLA-DX (wla-6502, wlalink).
set -e
cd "$(dirname "$0")"
# WLA-DX binaries: on your PATH, or set WLA=/path/to/wla-dx/binaries
WLA_BIN=${WLA:+$WLA/}
python3 gen7800.py
python3 gen7800_audio.py
${WLA_BIN}wla-6502 -o build_orion7800.o orion7800.s
printf '[objects]\nbuild_orion7800.o\n' > build_link.txt
${WLA_BIN}wlalink -r -S build_link.txt orion7800-bios.rom
rm -f build_orion7800.o build_link.txt
ls -l orion7800-bios.rom
# test cart (.a78 with header)
( cd test && ${WLA_BIN}wla-6502 -o tc.o testcart.s && printf '[objects]\ntc.o\n' > l.txt && ${WLA_BIN}wlalink -r l.txt tc.bin && rm -f tc.o l.txt )
python3 - <<'PY'
d=open('test/tc.bin','rb').read()
h=bytearray(128); h[0]=1; h[1:10]=b'ATARI7800'; h[17:17+12]=b'ORION TEST  '
h[49:53]=len(d).to_bytes(4,'big'); h[53]=0; h[54]=0; h[55]=1; h[56]=1; h[57]=0
h[100:128]=b'ACTUAL CART DATA STARTS HERE'
open('test/testcart.a78','wb').write(bytes(h)+d)
PY
