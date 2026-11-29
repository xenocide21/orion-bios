# Orion Game Boy Advance BIOS

A 16 KB GBA BIOS. The boot screen is a 240x160 bitmap version of the Orion
screen with a small stereo software synth:

- each star chimes, panned to where it sits, with an echo
- a filtered-noise swell builds
- the hit layers a sub drop, a crash and a chord
- a shine sweeps across ORION
- a sparkle plays as orion.frjoga.com appears

Then the screen fades to white and the game starts.

The system calls (SWIs) come from the
[Cult-of-GBA BIOS](https://github.com/Cult-of-GBA/BIOS) by DenSinH and
fleroviux (MIT). Its boot screen is replaced with the Orion one.

## Files

| File | What it is |
|---|---|
| `orion-gba-bios.bin` | The BIOS (16384 bytes) |
| `orion-gba-bios-preview.mp4` | The boot screen with sound, captured from mGBA |
| `orion_boot.c` | The boot screen and synth (C, ARM mode, no libc) |
| `gen_gba.py` | Makes `orion_data.h`: glow sprites, wordmark, lines, dust, notes |
| `cult/` | The Cult-of-GBA BIOS: reset code and every SWI. Its syntax is converted for LLVM's assembler, two bugs in `SoundGetJumpList` are fixed (marked "Orion fix"), and the boot screen is removed |
| `bios.ld`, `build.sh` | Link everything at `$00000000`, padded to 16 KB |
| `test/` | Hand-off test cart and an SWI test cart |

## Using it

- **mGBA** (RetroArch, Orion): put it in the system folder as `gba_bios.bin`.
  Set **Use BIOS** on and **Skip BIOS intro** off.
- mGBA skips any BIOS when the cartridge has no valid header logo, as a
  real GBA would refuse it. Commercial games have the logo. Homebrew without
  it starts straight away.

## Compatibility

The SWI test cart checks Div, Sqrt, CpuSet, ArcTan2, LZ77UnCompWram,
VBlankIntrWait, RLUnCompWram and BgAffineSet. All eight pass. The m4a sound
driver calls (`SoundDriverMain` and friends) are stubs, as in Cult-of-GBA.
Games normally carry their own copy of that driver.

Don't expect this BIOS to be as compatible as mGBA's built-in replacement. Use
it for the start-up screen, and switch back if a game misbehaves.

## Testing

`test/mkcart.sh some.gba` and `test/mkswicart.sh some.gba` build the test carts.
The logo is copied from a GBA ROM you supply; it isn't stored here.

## Building

`./build.sh` (clang, ld.lld, llvm-objcopy; Python 3 with numpy and Pillow).

## License

MIT. Orion code © Frank Gallucci (`LICENSE`); Cult-of-GBA BIOS © DenSinH and
fleroviux (`cult/LICENSE`). The wordmark is rendered from Montserrat (SIL Open
Font License, `MONTSERRAT-OFL.txt`).
