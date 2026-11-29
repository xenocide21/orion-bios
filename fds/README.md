# Orion FDS BIOS

A replacement BIOS (`disksys.rom`, 8 KB) for the Famicom Disk System. In place
of Nintendo's Mario and Luigi screen it plays the Orion boot screen. The
orion.frjoga.com constellation appears star by star, each star with a chime on
the FDS wavetable channel. The lines draw in, a swell builds, and ORION lands
on a hit with a white flash, then the URL fades in. After that the BIOS loads
the disk and starts the game.

The NES itself has no BIOS; only the Famicom Disk System add-on does, so this
works for FDS disk games (`.fds`).

## Files

| File | What it is |
|---|---|
| `orion-disksys.rom` | The BIOS. Use it wherever an emulator asks for `disksys.rom` |
| `orion-fds-boot-preview.mp4` | The boot screen with sound, captured from Mesen |
| `src/` | asm6f source, the graphics and sound generators, `build.py` |
| `src/test/` | Test program and disk builder used to check the BIOS |

## Using it

- **FCEUmm** (RetroArch, and the usual web NES core): put `orion-disksys.rom`
  in the system/BIOS folder as `disksys.rom`.
- **Mesen**: `disksys.rom` (or `FdsBios.bin`) in the system folder.
- **Nestopia**: won't work. It only accepts the two official BIOS dumps (CRC check).
- **Real hardware**: the original BIOS is a mask ROM inside the RAM adapter's
  RP2C33 chip, so it can't be swapped on an original unit. FPGA and flash-cart
  setups that load `disksys.rom` from a file, such as MiSTer and Everdrive N8,
  can use it. I have not tested those.

## Behaviour

- **Timing:** the boot screen lasts about 5.5 s; then the screen fades and the
  boot files load (disk loading is slow, as on a real FDS).
- **No disk:** "INSERT DISK" pulses under the logo until a disk is inserted.
- **Disk error:** "DISK ERROR nn" appears with the standard FDS error code.
  Eject and re-insert the disk to retry.
- **Soft reset of a running game:** goes straight back to the game, like the
  original BIOS.
- **License check:** the Nintendo license-screen check is not implemented, so
  any disk boots. That data belongs to Nintendo and is not included.

## Implementation

- **Base:** [FreeDiskSysROM](https://github.com/jamesathey/FreeDiskSysROM) by
  James Athey (LGPL-3.0), which provides the VRAM, joypad, delay, NMI/IRQ and
  utility routines. Its byte-skip IRQ mode is fixed here.
- **Written for this BIOS** (clean-room, from the NESdev wiki and Brad Taylor's
  FDS technical reference; no disassembly of Nintendo's BIOS was used):
  - all disk access: LoadFiles, AppendFile/WriteFile, the file-count calls,
    GetDiskInfo, and the low-level block/byte routines, all at the original
    entry-point addresses;
  - the boot loader, error/insert-disk screens, the Orion screen and the sound
    engine.
- **Byte transfer:** driven by the disk IRQ, like the original. It works with
  FCEUmm's simplified drive and with Mesen's gap- and timing-accurate drive.

## How it was tested

The test disk boots through the BIOS: the boot files load, including a CHR file
into video RAM. The test program then:

1. loads a non-boot file with LoadFiles;
2. saves a file with AppendFile;
3. reloads the saved file and compares the bytes;
4. calls GetDiskInfo.

All checks pass in both FCEUmm and Mesen. I also tested:
- a disk with a corrupt header: shows DISK ERROR 21;
- soft reset: returns straight to the game.

Not yet tested:
- commercial games;
- games that call the low-level disk routines directly (custom loaders);
- the "INSERT DISK" path, which I could only check visually by sharing code
  with the error screen;
- the Family BASIC keyboard routine, which is still a stub in FreeDiskSysROM.

## Building

```sh
git clone https://github.com/freem/asm6f && cc -O2 -o asm6f/asm6f asm6f/asm6f.c
cd src && ASM6F=../asm6f/asm6f python3 build.py
```

You need Python 3 with numpy and Pillow, and the Montserrat font (for the
wordmark). `build.py` regenerates the graphics and sound and places the code in
the gaps between the fixed BIOS entry points.

## License

LGPL-3.0 (see `LICENSE`), as FreeDiskSysROM requires. Anyone can use and
redistribute the BIOS as long as the source, including changes, stays
available. The wordmark is rendered from Montserrat (SIL Open Font License).
The sounds are synthesized.
