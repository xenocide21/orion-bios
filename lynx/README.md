# Orion Atari Lynx boot ROM

A 512-byte Lynx boot ROM. The seven Orion stars appear one by one, each with a
rising chime. Then ORION is drawn and plays a low note.

After that it does the original ROM's job:

- clears RAM
- selects cartridge block 0
- decrypts the cartridge's first loader frame (RSA with public exponent 3, in 51-byte blocks) to `$0200`
- jumps to `$0200`

A 512-byte ROM that must hold the decryption routine and its 51-byte key
doesn't leave room for much more. The screen is simpler than on the other
systems.

## Files

| File | What it is |
|---|---|
| `orion-lynx-boot.img` | The boot ROM (512 bytes, `$FE00-$FFFF`) |
| `orion-lynx-boot-preview.mp4` | The boot screen with sound, captured from Handy |
| `orion-lynx.s` | Source (WLA-DX, 65C02) |
| `emulator-patch/handy-accept-any-boot-rom.patch` | Lets Handy use a boot ROM that isn't Atari's |
| `test/` | Decryption test: random "ciphertext" carts and a reference decryptor |

## Using it

- **Handy** (RetroArch, Orion): put it in the system folder as `lynxboot.img`.
  Unpatched Handy checks the ROM's CRC and falls back to its built-in boot code
  for anything but Atari's ROM. The included patch drops that check.

## Compatibility

- `$FE00` (select cartridge block A) is kept where games expect it.
- The decryption follows the published algorithm (Wookie's work, as in Handy's
  `lynxdec.cpp`). On 1-block and 3-block test frames the ROM writes exactly the
  bytes Handy's reference decryptor produces.
- I had no commercial cartridge to run end to end. The loader the ROM produces
  is byte-for-byte what Handy's own built-in boot code produces.

## Building

`./build.sh` (WLA-DX on your PATH or `WLA=/path/to/binaries`). Build with
`-DHALT_TEST` to stop after decryption instead of jumping, for the RAM
comparison described in `test/mkcarts.py`.

## License

MIT (see `LICENSE`). The cartridge decryption key is Atari's public modulus,
as published in Handy and elsewhere.
