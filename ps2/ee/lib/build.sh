#!/bin/sh
# Builds libps2sdk-ee.a: the parts of ps2sdk's EE kernel library the BIOS's
# own programs use (syscall stubs, SIF command/RPC, LOADFILE, IOP control,
# glue). ps2sdk is Academic Free License 2.0. Freestanding: a few libc
# declarations come from shim/, their bodies from minilibc.c.
set -e
cd "$(dirname "$0")"
S=${PS2SDKSRC:?set PS2SDKSRC (see README.md)}
CC=${EECC:-mips64r5900el-ps2-elf-gcc}
AR=${CC%gcc}ar
CF="-march=r5900 -G0 -O2 -ffreestanding -nostdlib -fno-builtin -fno-pic -mno-abicalls -D_EE -Wno-implicit-function-declaration"
INC="-Ishim -I$S/ee/kernel/include -I$S/common/include -I$S/ee/kernel/src"
rm -rf obj; mkdir -p obj
objs() { make -s -C "$S/ee/kernel" PS2SDKSRC="$S" --eval 'print-%: ; @echo $($*)' "print-$1_OBJS" 2>/dev/null | sed 's/\.o\b//g'; }
build() {   # src list-name
	for o in $(objs "$2"); do
		$CC $CF $INC -DF_$o -c "$S/ee/kernel/src/$1" -o "obj/$2-$o.o"
	done
}
build kernel.S KERNEL
build sifcmd.c SIFCMD
build sifrpc.c SIFRPC
build loadfile.c LOADFILE
build iopcontrol.c IOPCONTROL
build glue.c GLUE
build fileio.c FILEIO
build thread.c THREAD
# memory card and controller RPC clients (OSDSYS's card format prompt)
$CC $CF $INC -I$S/ee/rpc/memorycard/include -c "$S/ee/rpc/memorycard/src/libmc.c" -o obj/libmc.o
$CC $CF $INC -I$S/ee/rpc/pad/include -D_XPAD -c "$S/ee/rpc/pad/src/libpad.c" -o obj/libpad.o
$CC $CF $INC -c minilibc.c -o obj/minilibc.o
rm -f libps2sdk-ee.a
$AR rcs libps2sdk-ee.a obj/*.o
