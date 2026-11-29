# Orion PS1 BIOS

A PlayStation BIOS whose boot screen draws the orion.frjoga.com constellation
star by star, with a chime for each star. Then the ORION wordmark lands on a
swell-and-hit sound, and the BIOS boots the disc.

It is **OpenBIOS** (the open-source, MIT-licensed PS1 BIOS replacement from the
PCSX-Redux project) with a new boot "shell". The shell is the program the
kernel runs before the game, in the slot where Sony's logo sits on a retail
console. It contains no Sony BIOS code.

## Files

| File | What it is |
|---|---|
| `orion-bios.bin` | 512 KB ROM image: emulators, or a replacement BIOS chip |
| `orion-bios-cart.bin` | 176 KB cheat-cartridge (EXP1) build, **not tested** |
| `orionshell/` | The boot screen: `main.c`, the asset generator, and the disc check |
| `patches/openbios-clang-lld.patch` | Changes to OpenBIOS so it builds correctly with clang/LLD |
| `toolchain/` | `mipsel-none-elf-*` wrappers around clang + ld.lld, plus `mips1fix.py` |
| `tools/` | Headless libretro test frontend, PS1 disc builder, hazard checkers |
| `testdisc/` | Small test program that turns the screen green once it boots |

## What happens at boot (NTSC timing)

- 0–2 s: the starfield fades in. Betelgeuse, Bellatrix, Rigel and Saiph appear, then the three belt stars. Each star chimes on a rising D-major pentatonic note, panned to where the star sits on screen.
- 2–3 s: the constellation lines draw in and a swell builds.
- About 3.25 s: a hit (sub drop, shimmering chord, sparkle arpeggio), a flash, and ORION appears, then orion.frjoga.com fades in.
- From about 5.5 s: once a bootable disc is found, everything fades out and the kernel boots the game.
- No bootable disc after 8 s: "INSERT A GAME DISC" pulses under the logo.
- Unlicensed or homebrew discs: when the drive refuses GetID, the shell carries on anyway, because the OpenBIOS kernel boots from SYSTEM.CNF and doesn't need the license.

## Using it

**DuckStation / PCSX-Redux / ePSXe:** select `orion-bios.bin` as the BIOS image.

**RetroArch, PCSX-ReARMed core** (the usual web PS1 core): put the file in the
system folder as `scph5501.bin` (or whichever name the core looks for) and set
*BIOS Selection* to auto. **Turn on "Show BIOS Bootlogo"**
(`pcsx_rearmed_show_bios_bootlogo`). If it's off, ReARMed skips the shell and
you never see the Orion screen.

**RetroArch, Beetle PSX:** put it in the system folder as `scph5501.bin` (or
`scph1001.bin` / `scph5500.bin` / `scph5502.bin`) with *Skip BIOS* off. Beetle
logs a SHA1 warning because the file isn't a Sony BIOS; that's expected. Beetle
only treats a disc as licensed if its SYSTEM.CNF boots a serial-style file name
(SLUS_/SCES_ and so on). Homebrew without one won't boot in Beetle under any
BIOS.

**Real hardware:**
- *BIOS chip:* program `orion-bios.bin` into a 512 KB EPROM/flash that fits
  your board revision and swap it in for (or switch it against) the original
  BIOS chip.
- *Cheat cartridge:* `orion-bios-cart.bin` is OpenBIOS's cartridge build,
  linked to run from the parallel port at 0x1F000000. Flash it to a cart that
  has writable flash. I could only link-check this one, not run it.

## How it was checked

- PCSX-ReARMed (interpreter and Lightrec dynarec) and Beetle PSX (Mednafen,
  cycle-accurate) were both driven headlessly by `tools/lr.py`. The intro plays
  with sound, then a test disc boots. Disc variants tested: PSX.EXE (ReARMed),
  a serial-named EXE (both cores), and a disc with no game (shows the insert
  message).
- `tools/hazards.py` reports 0 R3000 load-delay / HI-LO hazards in the kernel
  and the shell.
- `tools/mips1check.py`: no non-MIPS-I instructions. The single hit is the
  "OpenBIOS" ASCII signature, not code.
- **Not yet run on a real console.** OpenBIOS itself is still a work in
  progress; see `COMPATIBILITY.md` in the OpenBIOS tree for which commercial
  games are known to work.
- PAL: like the stock OpenBIOS shell, the boot screen runs in NTSC video mode
  on every console.

## Building

```sh
./build.sh /path/to/pcsx-redux          # ROM image
./build.sh /path/to/pcsx-redux cart     # cheat-cart image
```

You need LLVM 18 (clang, ld.lld, llvm-objcopy, llvm-ar), python3 with numpy
and Pillow, and a pcsx-redux checkout whose `src/mips` submodule
(pcsx-redux/nugget) is at `6f0951cf90e6b84a098b0eca4ff16f7b1dc8a8a8`.
`orionshell/gen_assets.py` regenerates the textures and the ADPCM sounds;
previews are in `orionshell/preview/`.

OpenBIOS is normally built with GCC. Building it with clang's experimental
MIPS-I backend turned up these problems, all fixed in the patch or the
toolchain wrapper:

- clang left load-delay hazards (a load moved into a branch delay slot) and
  HI/LO hazards. Fix: the delay-slot filler is disabled and every C/asm file
  goes through `mips1fix.py`, which inserts the NOPs GNU as adds for `-march=mips1`.
- LLVM's assembler silently dropped the relocation in `li $t0, %lo(sym)`, which
  sent every A0/B0/C0 syscall to address 0. Fixed by writing these as `addiu`.
- Divide-by-zero `teq` traps (MIPS II) were emitted: `-mno-check-zero-division`.
- LLD aligned the ROM copy of `.data` differently from GNU ld. Fixed by
  copying from `LOADADDR(.data)`.
- With no build-id note, clang folded the build-id check and read code as
  data: `--build-id=sha1`.
- Smaller fixes: `rfe` and `ctc2` hand-encoded, two-operand immediate forms
  expanded, `ALIGN(0x500)`, `OUTPUT_FORMAT("binary")`.
- With all the extra NOPs, the kernel's RAM data no longer fits under
  OpenBIOS's optional debug-monitor "code cave", so that reservation is off
  (`LDFLAGS_Release=-Os`).

## Credits and licenses

- OpenBIOS, nugget and the original tiny-shell disc check: MIT, © PCSX-Redux
  authors (`OPENBIOS-LICENSE.txt`). Orion's changes are also MIT.
- ORION wordmark: rendered from Montserrat (SIL Open Font License,
  `orionshell/MONTSERRAT-OFL.txt`) into a 4-bit texture.
- Constellation geometry: from the orion.frjoga.com mark.
- All sounds are synthesized from scratch in `gen_assets.py`.
