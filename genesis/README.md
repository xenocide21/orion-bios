# Genesis / Sega CD: Orion-CD-Bios

Orion-CD-Bios is an open source boot ROM for the Sega CD (Mega CD), the add-on
that attaches to the Mega Drive / Genesis. It replaces the stock 128 KB boot
ROM: the console shows the Orion boot screen with its sound, then starts the
disc. It contains no Sega code and was written from public hardware
information (HARDWARE.md).

Status: **first milestone works in emulators with the Orion test disc.**
Not yet run on a real Sega CD, and not yet tried with any commercial game.

## Files

| File | What it is |
|---|---|
| `orion-cd-bios.bin` | The boot ROM, 131072 bytes |
| `orion-cd-bios-preview.mp4` | Boot screen with sound, then the test disc starting (Genesis Plus GX) |
| `orion-cd-bios-screen.png` | Still of the finished screen |
| `src/main.s` | Main CPU code: vectors, call table at `$280`, boot animation, sub CPU start, hand-over |
| `src/sub.s` | Sub CPU program: CD drive and decoder driver, disc loader, PCM sounds, BIOS calls at `$5F00-$5FFF` |
| `src/hw.inc` | Hardware addresses and the boot handshake codes |
| `gen_assets.py` | Makes the tiles, tilemaps, palettes and PCM sounds (`src/gen/`) and the previews (`preview/`) |
| `build.sh` | Builds the image and prints its size and SHA-256 |
| `HARDWARE.md` | Hardware requirements, with sources |
| `ENTRY_POINTS.md` | BIOS entry points: what is implemented, what the test disc calls |
| `TEST_RESULTS.md` | Last test run: emulator, disc and result for each test |
| `testdisc/` | Test disc (IP + SP + data sectors) that exercises the BIOS calls |
| `tools/lr.py`, `tools/run_tests.py` | Headless libretro frontend (`--press` holds pad buttons) and the test runner |
| `tools/gpgx-debug/` | Debug build of Genesis Plus GX: BIOS call logs, memory dumps, profiling (see its README) |
| `tools/calls.py` | Summarizes the debug build's call logs and finds where two runs part |
| `tools/sheet.py`, `tools/disc_extract.py` | Screenshot contact sheets; a game disc's header, IP and SP |
| `tools/make_preview.sh` | Renders `orion-cd-bios-preview.mp4` |
| `OPEN_ISSUES.md` | What still fails in games, and how to debug it |

## What happens at boot (NTSC, 60 frames a second)

- The main CPU sets up the console, holds the sub CPU in reset, copies the sub
  program into PRG-RAM and the boot sounds after it, gives Word RAM to the sub
  CPU and starts it.
- 0-2 s: the starfield fades in, then Betelgeuse, Bellatrix, Rigel, Saiph and
  the three belt stars appear, each with a bell chime on a rising D major
  pentatonic note, panned to where the star sits. The chimes play on the CD
  unit's PCM chip.
- 2-3 s: the constellation lines draw in and a swell builds.
- 3.25 s: the hit: white flash, ORION appears.
- 3.75 s: orion.frjoga.com fades in with the sparkle: six rising bells,
  alternating right and left, as in the GBA, PS1 and PS2 boot sounds. They
  play live on the PCM chip from the bell sample, so they cost no sound RAM.
- Meanwhile the sub CPU reads the disc's table of contents, loads the first 32
  sectors into Word RAM, checks the `SEGADISCSYSTEM` / `SEGABOOTDISC` ID, copies
  the system program (SP) to `$6000` and hands Word RAM back.
- From 5.5 s, once the disc is loaded: everything fades out, the main CPU
  copies the initial program (IP) to `$FF0000`, the sub CPU starts the SP, and
  the main CPU jumps to the IP.
- No usable disc after 8 s: "INSERT A GAME DISC" pulses under the logo. The
  sub CPU keeps checking once a second.

## Using it

- **Genesis Plus GX** (RetroArch): put it in the system folder as
  `bios_CD_U.bin` (and `bios_CD_E.bin`, `bios_CD_J.bin` for other regions).
- **PicoDrive** (RetroArch): the same names work (`bios_CD_U.bin` etc.).
- **Real hardware:** program it into a 27C1024 / 27C210 class EPROM in place
  of the boot ROM. Not tried yet. See "Owner decisions" before doing this.

## Owner decisions (not made by the build)

1. **TMSS.** Consoles with the TMSS chip only start software that has the word
   `SEGA` at `$100` and writes `SEGA` to `$A14000`. The default image has
   neither, so it will not boot on a TMSS console. `TMSS=1 ./build.sh` adds
   both (and changes the SHA-256). Whether to ship that is a licensing call for
   the owner, so it is off by default.
2. **Retail discs and the security code.** Commercial discs start their IP with
   Sega's region security code, which calls the boot ROM's logo routine at
   `$000364`. Orion's `$000364` shows nothing and returns. Whether retail games
   then carry on is untested.

## Limits of this milestone

- Tested only with the Orion test disc. Many main CPU calls (font, map,
  decompression, DMA, palette fades) and the backup RAM, subcode and
  SETJMPTBL calls are stubs; see ENTRY_POINTS.md. Games that use them will fail.
- The CDSTAT block at `$5E80` uses Orion's own layout.
- CD audio: play/seek/pause work through the drive commands; no repeat or
  stop-at-track-end yet.
- Data reads are mode 1 only.
- The CDC error-correction bits have not been checked on hardware.
- PAL consoles run the same animation at 50 Hz (20% slower).

## How it was checked

`tools/run_tests.py` drives the libretro cores of Genesis Plus GX and
PicoDrive headlessly (`tools/lr.py`), with the Orion test disc. The test disc's
IP calls main-side entries; its SP calls the sub-side CDBIOS functions (status,
TOC, sector reads of 8, 20 and 12 sectors with a deliberately slow reader to
force re-seeking) and checks all 40 sectors of data. Results are read back
from main RAM and from the screen. See TEST_RESULTS.md.

## Building

```sh
./build.sh                  # orion-cd-bios.bin, prints size and SHA-256
testdisc/build.sh           # testdisc/orion-testdisc.iso + .cue
python3 tools/run_tests.py --gpgx /path/genesis_plus_gx_libretro.so --picodrive /path/picodrive_libretro.so
```

Needs GNU binutils for m68k (Debian/Ubuntu: `binutils-m68k-linux-gnu`; set
`CROSS=` for another prefix) and Python 3 with numpy and Pillow. The build is
reproducible: the same sources give the same SHA-256.

`src/brm_gen.s` and `src/vdpgfx_gen.s` are generated from `src/brm.c` and
`src/vdpgfx.c` by `gen_brm.sh` and committed, so
the normal build needs only binutils. Regenerating it needs `gcc-m68k-linux-gnu`.

## License

MIT (`LICENSE`). The wordmark is rendered from Montserrat (SIL Open Font
License, `MONTSERRAT-OFL.txt`). All sounds are synthesized in `gen_assets.py`. The backup RAM code in `src/brm.c`
is ported from Ian Karlsson's `buram` (MIT, `LICENSE.buram`).


Known problems and how to pick them up: `OPEN_ISSUES.md`.
