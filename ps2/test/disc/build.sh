#!/bin/sh
# Builds test/disc/orion-testdisc.iso (synthetic; no game content).
set -e
cd "$(dirname "$0")"
S=${PS2SDKSRC:?set PS2SDKSRC (see README.md)}
EE=mips64r5900el-ps2-elf-
CF="-march=r5900 -G0 -O2 -ffreestanding -fno-builtin -nostdlib -Wall -fno-pic -mno-abicalls -fno-strict-aliasing -D_EE -DNEWLIB_PORT_AWARE"
INC="-I../../ee/lib/shim -I$S/ee/kernel/include -I$S/common/include"
${EE}gcc $CF $INC -Wl,--no-warn-rwx-segments -Wl,-z,max-page-size=16 -T test.ld start.S testprog.c \
	../../ee/lib/libps2sdk-ee.a -lgcc -o testprog.elf
make -s -C ../ioprp PS2SDKSRC=$S >/dev/null
( cd ../ioprp && rm -rf img && mkdir img && cp irx/ortest.irx img/ORTEST && (cat ../../iop/IOPBTCONF; echo ORTEST) > img/IOPBTCONF \
  && rm -f IOPRP.IMG && cd img && ${ROMIMG:-$S/tools/romimg/bin/romimg} -c ../IOPRP.IMG IOPBTCONF ORTEST >/dev/null )
python3 ../../tools/mkps2iso.py orion-testdisc.iso ORIONTEST SYSTEM.CNF testprog.elf=ORTS_000.01 ../ioprp/IOPRP.IMG=IOPRP.IMG
