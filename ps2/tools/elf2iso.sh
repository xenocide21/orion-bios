#!/bin/sh
# Wrap a homebrew ELF in a bootable PS2 DVD image for testing the BIOS:
#   tools/elf2iso.sh program.elf out.iso
# The disc gets a SYSTEM.CNF whose BOOT2 starts the ELF (named PROGRAM.ELF).
set -e
elf=$1; iso=$2
[ -f "$elf" ] && [ -n "$iso" ] || { echo "usage: $0 program.elf out.iso" >&2; exit 1; }
t=$(mktemp -d)
printf 'BOOT2 = cdrom0:\\PROGRAM.ELF;1\r\nVER = 1.00\r\nVMODE = NTSC\r\n' > "$t/SYSTEM.CNF"
python3 "$(dirname "$0")/mkps2iso.py" "$iso" ORIONHB "$t/SYSTEM.CNF" "$elf=PROGRAM.ELF"
rm -rf "$t"
