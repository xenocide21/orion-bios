# Genesis / Sega CD: Orion-CD-Bios

Orion-CD-Bios is an open source boot ROM for the Sega CD (Mega CD), the add-on that attaches to the Mega Drive / Genesis. It replaces the stock 128 KB boot ROM so that a real Sega CD boots to the Orion logo and sound, then starts the disc.

Status: planned, not started.

## Scope

- Boot ROM for the Sega CD, 128 KB (1 Mbit), built to fit the stock boot ROM socket (27C1024 or 27C210 class parts).
- Boot animation and boot audio taken from the Orion project and modeled on the PS1 BIOS in `ps1/`.
- Runs on a real Sega CD after the ROM is flashed or replaced. Contains no Sega code. Written from public hardware information.

## Not in this folder

- The Mega Drive and 32X have no BIOS of their own, so nothing for them is planned here.
- No Sega ROMs or BIOS files are included or needed to build.

## Next steps

1. List the hardware requirements from public sources: sub-CPU start, Word RAM handoff, CD-ROM decoder access, and disc header checks.
2. Write the boot sequence and the boot animation and audio assets.
3. Build to exactly 128 KB and test in an emulator that runs Sega CD boot ROMs.

## License

MIT, like the rest of the Orion BIOS collection.
