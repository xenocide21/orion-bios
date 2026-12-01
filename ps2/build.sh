#!/bin/sh
# Builds the Orion PS2 BIOS: orion-ps2-bios.bin
# With ORION_DEBUG=1 it also writes orion-ps2-bios-debug.bin, whose INTRMAN
# prints an "IOP heartbeat" line every 5 seconds (see README.md).
# Needs the ps2dev toolchains (mips64r5900el-ps2-elf-*, mipsel-none-elf-*)
# on PATH, Python 3 with numpy and Pillow, and the Montserrat font.
set -e
cd "$(dirname "$0")"
: "${PS2SDKSRC:?set PS2SDKSRC to a ps2sdk tree with patches/ps2sdk-orion-fixes.patch applied and its IOP modules built (see README.md)}"
export PS2SDKSRC
EE=mips64r5900el-ps2-elf-
EECF="-march=r5900 -G0 -O2 -ffreestanding -fno-builtin -nostdlib -Wall -fno-pic -mno-abicalls -fno-strict-aliasing"
EELD="-Wl,--no-warn-rwx-segments -Wl,-z,max-page-size=16"
mkdir -p out

./reset/build.sh
./iop/iopboot/build.sh

# IOP modules: ps2sdk builds (AFL 2.0), named as the ROM knows them
IOPMODS=""
mkdir -p out/iop
while read name path; do
	case "$name" in ''|'#'*) continue;; esac
	cp "$PS2SDKSRC/iop/$path" "out/iop/$name"
	IOPMODS="$IOPMODS $name=out/iop/$name"
done < iop/modules.txt

# the boot sound module
( cd iop/orionsnd
  [ src/snd_data.c -nt gen_sound.py ] || PS2SDKSRC=$PS2SDKSRC python3 gen_sound.py
  make -s PS2SDKSRC=$PS2SDKSRC >/dev/null )
cp iop/orionsnd/irx/orionsnd.irx out/iop/ORIONSND
IOPMODS="$IOPMODS ORIONSND=out/iop/ORIONSND"

( cd ee/kernel
  ${EE}gcc $EECF $EELD -T kernel.ld entry.S main.c syscall.c thread.c intr.c gs.c sif.c exec.c -lgcc -o kernel.elf )
${EE}objcopy -O binary ee/kernel/kernel.elf out/kernel.bin

./ee/lib/build.sh
PSINC="-Iee/lib/shim -I${PS2SDKSRC}/ee/kernel/include -I${PS2SDKSRC}/common/include"
( cd ee/eeload
  ${EE}gcc $EECF -D_EE $(echo $PSINC | sed 's|-I\([^/]\)|-I../../\1|g') -c iopload.c -o iopload.o
  ${EE}gcc $EECF $EELD -T eeload.ld start.S eeload.c iopload.o ../lib/libps2sdk-ee.a -lgcc -o eeload.elf )
${EE}strip -o out/eeload.elf ee/eeload/eeload.elf

( cd ee/osdsys
  [ osd_assets.h -nt gen_osd.py ] || python3 gen_osd.py
  ${EE}gcc $EECF -D_EE -DNEWLIB_PORT_AWARE $(echo $PSINC | sed 's|-I\([^/]\)|-I../../\1|g') -I$PS2SDKSRC/ee/rpc/memorycard/include -I$PS2SDKSRC/ee/rpc/pad/include -D_XPAD -c disc.c -o disc.o
  ${EE}gcc $EECF -D_EE -DNEWLIB_PORT_AWARE $(echo $PSINC | sed 's|-I\([^/]\)|-I../../\1|g') -I$PS2SDKSRC/ee/rpc/memorycard/include -c cardmgr.c -o cardmgr.o
  ${EE}gcc $EECF $EELD -T osdsys.ld start.S osdsys.c disc.o cardmgr.o ../lib/libps2sdk-ee.a -lgcc -o osdsys.elf )
${EE}strip -o out/osdsys.elf ee/osdsys/osdsys.elf

printf '0230AC20261129' > out/romver.txt
# one ROMVER per region for the boot screen's region choice (ROMDRV picks)
ROMVERS=""
for r in A E J H; do
	printf "0230${r}C20261129" > out/romver_$r.txt
	ROMVERS="$ROMVERS ROMVER_$r=out/romver_$r.txt"
done
python3 mkrom.py out/orion-ps2-bios.bin RESET=reset/reset.bin ROMVER=out/romver.txt \
	KERNEL=out/kernel.bin EELOAD=out/eeload.elf OSDSYS=out/osdsys.elf \
	IOPBOOT=iop/iopboot/iopboot.bin IOPBTCONF=iop/IOPBTCONF $IOPMODS $ROMVERS
cp out/orion-ps2-bios.bin orion-ps2-bios.bin

if [ "${ORION_DEBUG:-0}" != 0 ]; then
	make -s -C "$PS2SDKSRC/iop/system/intrman" ORION_WATCHDOG=1 \
		IOP_OBJS_DIR=obj-watchdog/ IOP_BIN_DIR=irx-watchdog/ >/dev/null
	cp "$PS2SDKSRC/iop/system/intrman/irx-watchdog/intrman.irx" out/iop/INTRMAN-WATCHDOG
	python3 mkrom.py orion-ps2-bios-debug.bin RESET=reset/reset.bin ROMVER=out/romver.txt \
		KERNEL=out/kernel.bin EELOAD=out/eeload.elf OSDSYS=out/osdsys.elf \
		IOPBOOT=iop/iopboot/iopboot.bin IOPBTCONF=iop/IOPBTCONF \
		$(echo $IOPMODS | sed 's|INTRMAN=out/iop/INTRMAN|INTRMAN=out/iop/INTRMAN-WATCHDOG|') $ROMVERS >/dev/null
fi
