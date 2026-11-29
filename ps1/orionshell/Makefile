# Orion boot shell for OpenBIOS. Build OpenBIOS with OPENBIOS_SHELL=orionshell.
TARGET = shell
TYPE = bin
LDSCRIPT = ../shell/shell.ld

SRCS = \
../common/crt0/crt0.s \
../common/crt0/memory-c.c \
../common/crt0/memory-s.s \
../common/syscalls/printf.s \
cdrom.c \
assets.c \
main.c \

include ../common.mk

assets.c assets.h: gen_assets.py
	python3 gen_assets.py

main.o: assets.h

shell_data.o: shell.bin
	$(PREFIX)-objcopy -I binary --set-section-alignment .data=4 --rename-section .data=.rodata,alloc,load,readonly,data,contents -O $(FORMAT) -B mips $< $@
