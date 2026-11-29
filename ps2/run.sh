#!/bin/sh
# Run the ROM in the LRPS2 test rig: run.sh OUTDIR FRAMES SHOTS [extra lr.py args]
# Needs the headless libretro frontend (tools/lr.py from the repo's ps1 folder)
# and a PCSX2 libretro core whose debug output prints the [EE]/[IOP] lines.
LR=${LR:-/home/claude/tools/lr.py}
CORE=${CORE:-/home/claude/emu/lrps2/build/bin/pcsx2_libretro.so}
ROM=${ROM:-$(cd "$(dirname "$0")" && pwd)/orion-ps2-bios.bin}
out=$1; frames=$2; shots=$3; shift 3
mkdir -p "$out"
cd "$out" && LRPS2_SIO_LOG=1 python3 "$LR" "$CORE" - . \
  --frames "$frames" --shots "$shots" --opt pcsx2_bios=orion.bin --opt "pcsx2_renderer=Software (SW)" \
  --sysfile pcsx2/bios/orion.bin="$ROM" "$@" 2>&1 | grep "\[EE\]\|\[IOP\]\|\[PC\]\|\[CDVD\]\|\[IOPTRACE\]\|\[SPU\]\|frames"
