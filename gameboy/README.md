# Orion Game Boy and Game Boy Color boot ROMs

Two boot ROMs. Each one replaces the scrolling logo and "ding" with an Orion
start-up screen, then starts the cartridge exactly as the original does.

| | Game Boy (DMG) | Game Boy Color (CGB) |
|---|---|---|
| File | `orion-dmg-boot.bin` | `orion-gbc-boot.bin` |
| Size | 256 bytes (`$0000-$00FF`) | 2304 bytes (`$0000-$00FF` and `$0200-$08FF`) |
| Screen | The seven stars appear with rising chimes, then ORION lands with a flash and a noise hit | The full Orion screen in colour: stars fade in on their own palettes, lines draw, a swell, ORION lands white and settles to gold, then orion.frjoga.com; ends on white |
| Registers at `$0100` | A=$01 F=$B0 BC=$0013 DE=$00D8 HL=$014D SP=$FFFE | A=$11 F=$80 BC=$0000 DE=$FF56 HL=$000D SP=$FFFE |
| Preview | `orion-dmg-boot-preview.mp4` | `orion-gbc-boot-preview.mp4` |

Both unmap themselves with the write to `$FF50` at `$00FE`. Neither checks the
Nintendo logo in the cartridge header, so homebrew without it starts too. The
CGB ROM leaves VRAM and OAM cleared and every palette white. For a DMG
cartridge (header byte `$0143` bit 7 clear) it sets KEY0 to DMG compatibility
mode and loads grey palettes, as the real CGB boot ROM does.

## Files

| File | What it is |
|---|---|
| `orion-dmg.s`, `orion-gbc.s` | Source (WLA-DX, SM83) |
| `gen_gbc.py` | Makes `gbc_data.inc` (tiles, maps, line reveal, palettes, sound register writes) |
| `emulator-patch/binjgb-boot-rom-support.patch` | Boot ROM support for binjgb (the core Orion uses) |
| `test/` | Test cartridge (records the registers it's handed), native harness, preview maker |

## Using it

- **Orion / binjgb**: binjgb has no boot ROM support of its own. The patch
  adds it:
  - an `emulator_set_boot_roms()` call to make before `emulator_new_simple()`
  - an overlay on `$0000-$00FF` (plus `$0200-$08FF` on CGB) until `$FF50` is written
  - power-on state when a boot ROM is present
  - a flag in the save state, so rewind and netplay work during the boot screen

  States saved before the patch are 8 bytes shorter. Pad them with zeros and
  they load with the boot ROM off.
- **Other emulators** that accept custom boot ROMs should work with these
  files, but I haven't tested them.

## Building

`./build.sh` builds both ROMs (WLA-DX on your PATH or `WLA=/path/to/binaries`;
Python 3 with numpy and Pillow). `test/build.sh` builds the test carts, and the
harness too if `BINJGB` points at a patched binjgb `src/`.

## License

MIT (see `LICENSE`). The CGB wordmark is rendered from Montserrat (SIL Open
Font License, `MONTSERRAT-OFL.txt`).
