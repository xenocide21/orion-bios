# Orion BIOS collection

Replacement BIOS and boot ROM files for the consoles that need one, made for
[Orion](https://orion.frjoga.com). Every system gets the same boot screen.
The Orion constellation appears star by star, each star with a chime, then
ORION lands with a hit and orion.frjoga.com appears. After that the BIOS starts the game.

None of these files contain code from the original console makers. Each folder
holds the source, the compiled file, a preview video with sound, and the test
programs used to check it.

| Folder | System | File | Size | Tested in | License |
|---|---|---|---|---|---|
| [`ps1/`](ps1) | PlayStation | `orion-bios.bin` | 512 KB | PCSX-ReARMed, Beetle PSX | MIT (OpenBIOS based) |
| [`fds/`](fds) | Famicom Disk System | `orion-disksys.rom` | 8 KB | FCEUmm, Mesen | LGPL-3.0 (FreeDiskSysROM based) |
| [`atari7800/`](atari7800) | Atari 7800 | `orion7800-bios.rom` | 4 KB | ProSystem | MIT |
| [`mastersystem/`](mastersystem) | Sega Master System | `orion-sms-bios.sms` | 16 KB | Genesis Plus GX | MIT |
| [`gameboy/`](gameboy) | Game Boy / Game Boy Color | `orion-dmg-boot.bin`, `orion-gbc-boot.bin` | 256 B / 2304 B | binjgb (with the included patch) | MIT |
| [`gba/`](gba) | Game Boy Advance | `orion-gba-bios.bin` | 16 KB | mGBA | MIT (Cult-of-GBA BIOS based) |
| [`lynx/`](lynx) | Atari Lynx | `orion-lynx-boot.img` | 512 B | Handy (with the included patch) | MIT |
| [`ps2/`](ps2) | PlayStation 2 (work in progress) | `orion-ps2-bios.bin` | 4 MB | PCSX2 (libretro core) | MIT + AFL 2.0 (ps2sdk modules) |
| [`genesis/`](genesis) | Sega CD (Mega CD), first milestone | `orion-cd-bios.bin` | 128 KB | Genesis Plus GX, PicoDrive (Orion test disc only) | MIT |

## File names emulators look for

| System | Rename to | Notes |
|---|---|---|
| PlayStation | `scph5501.bin` (or the name your core wants) | PCSX-ReARMed: turn on "Show BIOS Bootlogo" |
| Famicom Disk System | `disksys.rom` | Nestopia only accepts the official dumps |
| Atari 7800 | `7800 BIOS (U).rom` | |
| Master System | `bios_U.sms` (also `bios_E.sms`, `bios_J.sms`) | Genesis Plus GX: set "System BIOS" to enabled |
| Game Boy | `dmg_boot.bin` / `cgb_boot.bin` (Orion); other emulators have their own names | needs boot ROM support in the emulator |
| Game Boy Advance | `gba_bios.bin` | mGBA: "Use BIOS" on, "Skip BIOS intro" off |
| Lynx | `lynxboot.img` | Handy only accepts Atari's ROM unless patched |
| PlayStation 2 | any name in PCSX2's `bios` folder | select it in PCSX2's BIOS settings |
| Sega CD / Mega CD | `bios_CD_U.bin` (also `bios_CD_E.bin`, `bios_CD_J.bin`) | Genesis Plus GX and PicoDrive |

## Building

Every folder has a `build.sh`. The tools needed are:

- [WLA-DX](https://github.com/vhelin/wla-dx) for the 7800, Master System, Game Boy and Lynx files
- clang and LLD for the PlayStation and GBA files
- asm6f for the FDS file
- GNU binutils for m68k (`binutils-m68k-linux-gnu`) for the Sega CD file
- Python 3 with numpy and Pillow, for the graphics and sound generators
- the ps2dev toolchains and ps2sdk for the PS2 BIOS (see `ps2/README.md`)

The wordmark and URL are rendered from the Montserrat typeface (SIL Open
Font License, included as `MONTSERRAT-OFL.txt`).

## Licenses

The Orion code is MIT licensed (see `LICENSE`). The PlayStation BIOS builds on
OpenBIOS from PCSX-Redux (MIT). The GBA BIOS builds on the Cult-of-GBA BIOS
(MIT; its license is in `gba/cult/LICENSE`). The FDS BIOS is LGPL-3.0 because
it builds on FreeDiskSysROM by James Athey. The PS2 BIOS uses ps2sdk's IOP
modules and EE library code (Academic Free License 2.0), modified; the notices that
ship with the PS2 ROM are in `ps2/THIRD-PARTY-NOTICES.txt`. Each folder states its own terms.

## Trademarks

Orion is an independent project. It is not affiliated with, endorsed by or
sponsored by Sony Interactive Entertainment, Nintendo, Sega, Atari or any
other console maker. PlayStation, PS1, PS2, Game Boy, Game Boy Color, Game Boy
Advance, Famicom Disk System, Master System, Atari 7800 and Lynx are
trademarks of their respective owners (as are Sega CD, Mega CD, Mega Drive and
Genesis), used here only to say which hardware
each BIOS is made for. Orion includes no original console BIOS and no game.
