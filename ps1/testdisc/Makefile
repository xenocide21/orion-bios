# Test "game" that paints the screen green: proves the BIOS handed off to the disc.
#   make MIPS=/path/to/pcsx-redux/src/mips PATH=../toolchain/bin:$PATH
#   python3 ../tools/mkpsxbin.py testdisc ORIONTEST SYSTEM.CNF testgame.ps-exe=SLUS_000.01
# (SYSTEM.CNF: BOOT = cdrom:\SLUS_000.01;1 -- Beetle PSX only treats serial-named boot files as licensed)
MIPS ?= ../../pcsx-redux/src/mips
TARGET = testgame
TYPE = ps-exe
SRCS = $(MIPS)/common/crt0/crt0.s testgame.c
include $(MIPS)/common.mk
