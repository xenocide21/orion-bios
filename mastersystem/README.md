# Orion Master System BIOS

A 16 KB replacement for the Sega Master System BIOS. It plays the Orion boot
screen: stars with PSG chimes, the constellation lines, a noise swell, then
ORION on a hit and orion.frjoga.com. After that it starts the cartridge.

## Files

| File | What it is |
|---|---|
| `orion-sms-bios.sms` | The BIOS (16384 bytes) |
| `orion-sms-bios-preview.mp4` | The boot screen with sound, captured from Genesis Plus GX |
| `orion-sms-bios-screen.png` | Still of the finished screen |
| `orionsms.s` | Source (WLA-DX, Z80) |
| `gen_sms.py` | Makes `data.inc` (tiles, map runs, line reveal, sprites, PSG events) |
| `test/` | Test cartridge: turns the screen green and records what it was handed |

## Using it

- **Genesis Plus GX** (RetroArch, Orion): copy it into the system folder as
  `bios_U.sms`, and as `bios_E.sms` and `bios_J.sms` for PAL and Japanese
  games. Then set **System BIOS** (`genesis_plus_gx_bios`) to enabled. With
  the option on and no file present, GPGX starts the cartridge directly.

## How it hands over

The BIOS silences the PSG and writes `$A8` to the memory control port
(`$3E`): cartridge slot on, BIOS off. It also stores that value at `$C000`,
where games expect to find it. The switch runs from a 7-byte stub copied to
RAM at `$C010`, which then jumps to `$0000`.

## Limits

The cartridge header (`TMR SEGA`) and checksum aren't checked, so homebrew
without a valid header boots too.

## Building

`./build.sh` (WLA-DX on your PATH or `WLA=/path/to/binaries`; Python 3 with
numpy and Pillow).

## License

MIT (see `LICENSE`). The wordmark is rendered from Montserrat (SIL Open Font
License, `MONTSERRAT-OFL.txt`).
