#!/bin/bash
# Build the Orion Master System BIOS (and the test cart). Needs WLA-DX (wla-z80, wlalink).
set -e
cd "$(dirname "$0")"
# WLA-DX binaries: on your PATH, or set WLA=/path/to/wla-dx/binaries
WLA_BIN=${WLA:+$WLA/}
python3 gen_sms.py
${WLA_BIN}wla-z80 -o build_sms.o orionsms.s
printf '[objects]\nbuild_sms.o\n' > build_link.txt
${WLA_BIN}wlalink -r -S build_link.txt orion-sms-bios.sms
rm -f build_sms.o build_link.txt
ls -l orion-sms-bios.sms
( cd test && ${WLA_BIN}wla-z80 -o tc.o testcart.s && printf '[objects]\ntc.o\n' > l.txt && ${WLA_BIN}wlalink -r l.txt testcart.sms && rm -f tc.o l.txt )
