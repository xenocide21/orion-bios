# Orion Atari 7800 BIOS

A 4 KB replacement for the Atari 7800 BIOS (`7800 BIOS (U).rom`). Atari's
logo screen is replaced by the Orion boot screen. Stars appear one by one with
TIA chimes, the constellation lines draw in, and ORION lands on a hit with a
flash. Then orion.frjoga.com appears and the cartridge starts.

## Files

| File | What it is |
|---|---|
| `orion7800-bios.rom` | The BIOS (4096 bytes, `$F000-$FFFF`) |
| `orion7800-bios-preview.mp4` | The boot screen with sound, captured from ProSystem |
| `orion7800-bios-screen.png` | Still of the finished screen |
| `orion7800.s` | Source (WLA-DX, 6502) |
| `gen7800.py`, `gen7800_audio.py` | Make `gfx.inc` (MARIA display lists and graphics) and `audio.inc` (TIA events) |
| `test/` | Test cartridge: turns the screen green and sets a marker once it runs |

## Using it

- **ProSystem** (RetroArch, Orion): put it in the system folder as
  `7800 BIOS (U).rom`. ProSystem runs the BIOS before the cartridge whenever
  the file is there.

## How it hands over

The screen runs in MARIA 160A mode with double-buffered display lists. When it
finishes, a few bytes copied to RAM at `$2300` run `LDA #$16 / STA INPTCTRL /
JMP ($FFFC)`. That locks the console in 7800 mode with the cartridge mapped,
and jumps to the cartridge's reset vector.

## Limits

- The cartridge's digital signature isn't checked, so homebrew without one
  boots too.
- There's no fallback to 2600 mode, so on real hardware with this ROM fitted,
  2600 cartridges won't start. (ProSystem only runs 7800 games anyway.)

## Building

`./build.sh` (needs WLA-DX on your PATH or `WLA=/path/to/binaries`, plus Python
3 with numpy and Pillow).

## License

MIT (see `LICENSE`). The wordmark is rendered from Montserrat (SIL Open Font
License, `MONTSERRAT-OFL.txt`).
