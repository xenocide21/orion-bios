#!/bin/sh
# Debug helper: rebuild ps2sdk's CDVDMAN with verbose logging on (1) or off (0).
S=${PS2SDKSRC:-/home/claude/emu/ps2sdk}
f=$S/iop/cdvd/cdvdman/src/cdvdman.c
sed -i "s/^static int g_verbose_level = [0-9];/static int g_verbose_level = $1;/" $f
make -s -C $S/iop/cdvd/cdvdman PS2SDKSRC=$S 2>&1 | grep error:
