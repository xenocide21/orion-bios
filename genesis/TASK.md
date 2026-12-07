# Task brief: Orion-CD-Bios (first build target)

## Goal

Build a Sega CD (Mega CD) boot ROM, 128 KB, that replaces the stock boot ROM. A real Sega CD must boot it to the Orion logo with boot audio, then start the disc. It must contain no Sega code.

## Hard constraints

- Clean-room. Write from public hardware information only. Do not copy, disassemble, or reproduce Sega's boot ROM or any Sega binary.
- Output is exactly 131072 bytes (128 KB), built to fit a 27C1024 or 27C210 class socket.
- License MIT, like the rest of the Orion BIOS collection.
- No Sega ROMs, BIOS files, or copyrighted material in the repo.

## First milestone (testable now)

1. Boot: the sub-CPU starts from the ROM, initializes the hardware, and reaches a stable state.
2. Logo and audio: the Orion boot animation and boot audio play, modeled on ps1/ (PS1 BIOS approach).
3. Disc start: a Sega CD disc loads and its game starts.

Test in Sega CD emulators with a replacement BIOS slot, using Sega CD games the owner already has. Genesis Plus GX and PicoDrive are candidates. Record which emulator and game each result comes from.

## Known risk: BIOS entry points

Sega CD games call routines in the stock BIOS through a jump table. A clean-room BIOS must provide the entry points the test games use, or those games will fail. Build a list of which entry points the test games call before writing the table. This is the main compatibility risk and should be checked early.

## Next steps for the agent

1. Write the hardware requirements list from public sources (sub-CPU start, Word RAM handoff, CD-ROM decoder interface, disc header check).
2. Build the boot sequence and the logo and audio assets.
3. Build the 128 KB image, check its size, and record the SHA-256 of each build.
4. Run the first milestone tests and report results per emulator and game.
