#!/bin/sh
# Builds test/disc/orion-testdisc.iso (synthetic; no game content).
set -e
cd "$(dirname "$0")"
S=${PS2SDKSRC:?set PS2SDKSRC (see README.md)}
EE=mips64r5900el-ps2-elf-
CF="-march=r5900 -G0 -O2 -ffreestanding -fno-builtin -nostdlib -Wall -fno-pic -mno-abicalls -fno-strict-aliasing -D_EE -DNEWLIB_PORT_AWARE"
# 512 KB of known words for the segment check (testprog.c)
python3 -c "import struct,sys; sys.stdout.buffer.write(b''.join(struct.pack('<I',(i*2654435761)&0xffffffff) for i in range(131072)))" > pattern.bin
# srcfile.bin / eenull.bin: ps2sdk's alarm kernel patch (ee/kernel/src/srcfile,
# eenull; AFL 2.0), prebuilt here because they need ps2sdk's EE build.
INC="-I../../ee/lib/shim -I$S/ee/kernel/include -I$S/common/include"
# the few pieces of ps2sdk's EE CD library the test uses (sceCdInit, sceCdMmode)
rm -rf cdobj && mkdir -p cdobj/stub/sys && touch cdobj/stub/time.h cdobj/stub/sys/_tz_structs.h cdobj/stub/osd_config.h
CDI="$INC -Icdobj/stub -I$S/ee/rpc/cdvd/include -I$S/ee/rpc/cdvd/src"
for F in _libcdvd_internals sceCdInit _CdSemaInit _CdSemaExit; do
	${EE}gcc $CF $CDI -DF_$F -c $S/ee/rpc/cdvd/src/libcdvd.c -o cdobj/l_$F.o; done
${EE}gcc $CF $CDI -DF__ncmd_internals -c $S/ee/rpc/cdvd/src/ncmd.c -o cdobj/n_int.o
for F in _scmd_internals _CdSyncS _CdCheckSCmd sceCdMmode; do
	${EE}gcc $CF $CDI -DF_$F -c $S/ee/rpc/cdvd/src/scmd.c -o cdobj/s_$F.o; done
${EE}gcc $CF $INC -Wl,--no-warn-rwx-segments -Wl,-z,max-page-size=16 -T test.ld start.S testprog.c \
	cdobj/*.o ../../ee/lib/libps2sdk-ee.a -lgcc -o testprog.elf
make -s -C ../ioprp PS2SDKSRC=$S >/dev/null
( cd ../ioprp && rm -rf img && mkdir img && cp irx/ortest.irx img/ORTEST && (cat ../../iop/IOPBTCONF; echo ORTEST) > img/IOPBTCONF \
  && head -c 131072 /dev/zero > img/PADDING \
  && rm -f IOPRP.IMG && cd img && ${ROMIMG:-$S/tools/romimg/bin/romimg} -c ../IOPRP.IMG IOPBTCONF ORTEST PADDING >/dev/null )
# any small IOP module will do for the "load a module from the disc" check
make -s -C $S/iop/cdvd/cdvdstm PS2SDKSRC=$S >/dev/null
make -s -C ../memclr PS2SDKSRC=$S >/dev/null
python3 ../../tools/mkps2iso.py orion-testdisc.iso ORIONTEST SYSTEM.CNF testprog.elf=ORTS_000.01 ../ioprp/IOPRP.IMG=MODULES/IOPRP.IMG \
	$S/iop/cdvd/cdvdstm/irx/cdvdstm.irx=MODULES/CDVDSTM.IRX ../memclr/irx/memclr.irx=MODULES/MEMCLR.IRX
