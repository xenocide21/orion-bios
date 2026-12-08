# Orion-CD-Bios: BIOS entry points

Disc software reaches the boot ROM through fixed addresses. This file lists
them, says which ones the test discs call, and what Orion-CD-Bios does for
each. Addresses and function codes come from public sources (see
HARDWARE.md, mainly Megadev [MD]); none of the behaviour was copied from a
Sega ROM.

Status key: **impl** = implemented, **part** = implemented with limits (see
notes), **stub** = present, returns at once without doing the work.

## Which entry points the test discs call

Only one disc could be tested: the **Orion test disc** (`testdisc/`, built
from source in this repo). No commercial or third-party Sega CD games were
available in the build environment, so the lists for real games still have to
be made by running the owner's games (see "Finding the calls a game makes").

| Disc | Side | Entry points called |
|---|---|---|
| Orion test disc (IP) | main | `$0002AC` load default VDP regs, `$0002A0` clear VRAM, `$0002D8` display on, `$00033C` PRNG, `$000380` to BCD, `$00037C` to BCD byte; writes the level 6 slot address at `$FFFD08`; reads `$FFFDB5` (VDP register cache) and `$FFFE2A` (random value) |
| Orion test disc (SP) | sub | SP header entries via USERCALL0/1/2 (`$5F28`/`$5F2E`/`$5F34`); `$5F10` WAITVSYNC; `$5F22` CDBIOS with codes `$81` CDBSTAT, `$83` CDBTOCREAD, `$20` ROMREADN, `$8A` CDCSTAT, `$8B` CDCREAD, `$8C` CDCTRN, `$8D` CDCACK, `$80` CDBCHK, `$89` CDCSTOP; reads `$5E80` (CDSTAT) |

Every one of these passed in Genesis Plus GX and PicoDrive (TEST_RESULTS.md).

## Main CPU: call table at `$000280`

4-byte entries (`bra.w`). Names from [MD]. Registers as documented there.

| Addr | Name | Status | Notes |
|---|---|---|---|
| 280 | BIOS_ENTRY | impl | restarts the boot ROM |
| 284 | RESET | impl | restarts the boot ROM |
| 288 | INIT | stub | undocumented |
| 28C | INIT_SP | stub | undocumented |
| 290 | VBLANK_HANDLER | part | IFL2, comm register sync (with the flag handshake, see 344), palette cache copy, user call `$FFFDA8` when bit 1 of `$FFFE26`, counter `$FFFE27`, pad read |
| 294 | SET_HBLANK | impl | a1 -> `$FFFD0E`, gate array HINT vector -> `$FFFD0C` |
| 298 | READ_JOYPAD | part | 3-button pads only; bit order S A C B R L D U is Orion's choice |
| 29C | DETECT_CONTROLLER | part | always reports a joypad (`$0D`) |
| 2A0 | CLEAR_VRAM | impl | no DMA |
| 2A4 | CLEAR_TABLES | impl | planes A/B, window, first sprite |
| 2A8 | CLEAR_VSRAM | impl | |
| 2AC | LOAD_DEFAULT_VDP_REGS | impl | register list as documented in [MD]; cached at `$FFFDB4` |
| 2B0 | LOAD_VDP_REGS | impl | a1 -> 0-terminated list |
| 2B4 | VDP_FILL | impl | |
| 2B8 | VDP_FILL_CLEAR | impl | |
| 2BC | DMA_FILL_CLEAR | part | done without DMA |
| 2C0 | DMA_FILL | part | done without DMA |
| 2C4 / 2C8 | LOAD_MAP / LOAD_MAP_TEMPLATE | impl | d0.l VDP command, d1.w width-1, d2.w height-1, a1 -> words (2C8: bytes, d3 high byte as template). Rows are the plane-width word at `$FFFE2E` apart (bytes per row; LOAD_DEFAULT_VDP_REGS sets 128). Tested with Dark Wizard. |
| 2CC | PLANE_FILL | impl | as LOAD_MAP, d3.w written everywhere |
| 2D0 / 2D4 | DMA_XFER / DMA_XFER_WORD_RAM | impl | d0.l VDP address in command layout (the write code is added: Dark Wizard passes `$1C000002`), d1.l source, d2.w words. Real 68000 DMA; turns on the DMA bit in register 1 and its cache. 2D4 moves the source one word ahead and writes the first word by CPU (the Word RAM DMA delay). A CPU copy instead halved Dark Wizard's frame rate. |
| 2D8 | VDP_DISP_ENABLE | impl | |
| 2DC | VDP_DISP_DISABLE | impl | |
| 2E0, 2E4 | LOAD_PAL, LOAD_PAL_UPDATE | impl | a1 -> byte CRAM offset, byte count-1, colour words; copied to the cache at `$FFFB80`. 2E4 also sets the palette-update flag (bit 0 of `$FFFE29`). Dark Wizard fades with it. |
| 2E8 | COPY_PAL | impl | `$FFFB80` -> CRAM when the palette-update flag is set, then clears it |
| 2EC / 2F0 | GFX_DECOMP / GFX_DECOMP_RAM | impl | Nemesis data at a1 to the VDP (address set by the caller) or to a2. Decoder written from the public format description (`src/vdpgfx.c`). Tested with Dark Wizard. |
| 2F4 | PROCESS_ENTITIES | stub | |
| 330 | MAP_DECOMP | impl | Enigma data at a1 to words at a2, d0.w added to each tile word. Decoder written from the public format description (`src/vdpgfx.c`). Tested with Dark Wizard. |
| 2F8 | CLEAR_RAM | part | a0 = start, d7 = longs |
| 2FC, 300 | (unknown), DISP_SPROBJ | stub | |
| 304 | VBLANK_WAIT | impl | d0 = flags |
| 308 | VBLANK_WAIT_DEFAULT | impl | |
| 30C, 310 | COPY_SPRLIST, (unknown) | stub | |
| 314 | SET_HBLANK_WORK_RAM | part | same as 294 |
| 318 | DISABLE_HBLANK | impl | |
| 31C-334 | PRINT, LOAD_1BPP_TILES, LOAD_FONT, LOAD_FONT_DEFAULTS, INPUT_REPEAT_DELAY, MAP_DECOMP, LOAD_STAMP_MAP | stub | no font in the ROM |
| 338 | PRNG_MOD | impl | d0 = modulus |
| 33C | PRNG | impl | 16-bit LFSR, value at `$FFFE2A` |
| 340 | CLEAR_COMM | impl | |
| 344 | COMM_SYNC | impl | IFL2, then the flag handshake when sub bit 0 is set: main bit 0 set, main bit 1 flipped, wait (Orion timeout) for the sub's INT2 routine to flip sub bit 1, then command cache -> registers (cache cleared, so each command is sent once) and status registers -> cache. Without sub bit 0: plain copy. Tested with Final Fight CD. |
| 348-34C | (comm / unknown) | stub | |
| 350 | SET_COMCMD0_1 | impl | d0.w, d1.w -> command words 0-1 cache. Final Fight CD sends raw CD BIOS codes this way. |
| 354 | SET_COMCMD4_5 | impl | d0.w, d1.w -> command words 4-5 cache. Inferred by elimination, unverified. |
| 358 | SET_COMCMD6_7 | impl | d0.w, d1.w -> command words 6-7 cache. Final Fight CD sends sound commands this way. |
| 35C | SET_COMCMD2_3 | impl | d0.w, d1.w -> command words 2-3 cache. Final Fight CD sends game commands this way. |
| 360 | TRIGGER_IFL2 | impl | |
| 364 | SEGA_LOGO | stub | **called by retail security code**; Orion shows no logo and returns |
| 368 | SET_VBLANK | impl | a1 -> `$FFFD08` |
| 36C-378 | LOAD_MAP_HORIZ, (unknown), DMA_COPY, (unknown) | stub | |
| 37C | TO_BCD_BYTE | part | d0.b in/out (register use is Orion's guess) |
| 380 | TO_BCD | part | d0.w in/out (register use is Orion's guess) |
| 384 | BLANK_DISPLAY | part | display off |
| 388-3A0 | PAL_FADEOUT, PAL_FADEIN, SET_FADEIN_PAL, DMA_QUEUE, (unknown), ADD_TIME_VALUES, (unknown) | stub | |

Main jump slots at `$FFFD00` (see HARDWARE.md §7): all present; defaults are
`rte` for interrupts and traps, a red-screen halt for errors, and a VBLANK
handler that raises IFL2.

## Sub CPU: `$5F22` CDBIOS (function code in d0.w)

| Code | Name | Status | Notes |
|---|---|---|---|
| 02 | MSCSTOP | impl | |
| 03 / 04 | MSCPAUSEON / OFF | impl | |
| 05 / 06 / 07 | MSCSCANFF / FR / OFF | impl | |
| 08 / 09 | ROMPAUSEON / OFF | impl | |
| 0A | DRVOPEN | impl | |
| 10 | DRVINIT | part | closes tray, re-reads TOC, optional play |
| 11 / 12 / 13 | MSCPLAY / PLAY1 / PLAYR | part | all play from the track start to the end of the disc; no stop-at-end or repeat yet |
| 14 | MSCPLAYT | impl | |
| 15 / 19 | MSCSEEK / SEEK1 | impl | |
| 16 | MSCSEEKT | impl | |
| 17 | ROMREAD | impl | sequential from a sector, no end |
| 18 | ROMSEEK | impl | |
| 20 | ROMREADN | impl | tested |
| 21 | ROMREADE | part | second value taken as the last sector (inclusive) |
| 80 | CDBCHK | impl | tested |
| 81 | CDBSTAT | impl | returns a0 = `$5E80`, 32 bytes, layout per the BIOS manual and megadev `struct BiosStatus`: bios_status.w (stop $0000, play $0100, scan $0300, pause $0500, seek $0800, no disc $1000, reading TOC $2000, tray open $4000; $8000 while a drive command is pending), led.w, drive status BP0-15 (track at +7, absolute time at +8, relative time at +12, first/last track at +16/+17), volume.l, header.l. Track and times come from drive reports that INT4 requests in rotation. Status codes for seek and scan are Orion's reading of a partly unreadable manual page. Tested with Final Fight CD. |
| 82 | CDBTOCWRITE | stub | |
| 83 | CDBTOCREAD | impl | tested |
| 84 | CDBPAUSE | part | value stored, not used |
| 85 / 86 | FDRSET / FDRCHG | part | FDRCHG jumps straight to the target volume |
| 87 / 88 | CDCSTART / CDCSTARTP | impl | |
| 89 | CDCSTOP | impl | tested |
| 8A | CDCSTAT | impl | tested |
| 8B | CDCREAD | impl | leaves the destination the game set. Host-read destinations (2, 3) get the 4 header bytes then 2048 data bytes, as Dark Wizard reads them from the port itself; DMA destinations get the data only (Final Fight). |
| 8C | CDCTRN | impl | header (2 words) to a1, then 2048 bytes to a0; a0 += $800, a1 += 4. Returns carry set after about 2 ms when no data comes (Rebel Assault flushes with it after CDCSTOP); the checks are spaced so emulators do not idle the CPU as a poll loop. |
| 8D | CDCACK | impl | tested |
| 8E-94 | SCDINIT ... SCDPQL (subcode) | stub | return carry set |
| 95 | LEDSET | part | blinking shown as steady |
| 96 | CDCSETMODE | part | value stored, mode 1 only |
| 97 / 98 | WONDERREQ / WONDERCHK | stub | carry set |
| other | | stub | carry clear |

Other sub-side slots:

| Addr | Name | Status | Notes |
|---|---|---|---|
| 5F0A | SETJMPTBL | impl | a1 -> module header, a0 -> first slot. Fills one `jmp` slot per entry-table word; flag byte set: calls the start code first and installs only on carry set; follows the link at +$10. Behaviour from the megadev notes. Tested with Dark Wizard (loads a second sub module and re-points USERCALL0-2). |
| 5F10 | WAITVSYNC | impl | tested |
| 5F16 | BURAM | impl | d0 0-8: BRMINIT, BRMSTAT, BRMSERCH, BRMREAD, BRMWRITE, BRMDEL, BRMFORMAT, BRMDIR, BRMVERIFY on the 8 KB internal backup RAM. On-disk format and ECC from Ian Karlsson's MIT `buram` tool (`src/brm.c`, `LICENSE.buram`). Unformatted RAM is formatted at boot. Tested with Sonic CD (US): after boot the backup RAM is byte-identical to the one a real BIOS leaves. Cartridge RAM is not supported. |
| 5F1C | (CDBOOT) | stub | |
| 5F28-5F3A | USERCALL0-3 | impl | set from the SP header; 0 init, 1 main (called in a loop), 2 from INT2 |
| 5F40-5FFA | exception, interrupt and trap slots | impl | INT2/4/5 are the BIOS's; others `rte` or halt |

## Finding the calls a game makes

To build the per-game list on the owner's machine: boot the game with
Orion-CD-Bios in a Sega CD emulator that has a debugger for both CPUs,
break on execution of `$000280-$0003A3` on the main CPU and of
`$5F0A-$5F3F` on the sub CPU, and log d0 at each stop on `$5F22`. Record game name, region and the calls hit, then add them to the
table above. Games that call stubbed entries are the first to fail.

### Sub RAM reserved for retail patches

`$0500-$053F` holds no code. Japanese retail security code writes `$6006` (`bra.s +6`) to `$0528` with the sub bus held.


### Handover state

The SP starts with Word RAM in 1M mode and RET set (`$FF8003` = `$05`), as a
real BIOS leaves it; Road Avenger's main program swaps 1M banks and copies
stale data without it.

### Main RAM slots and crash dumps

`$FFFDAE` (BRAM cartridge entry) returns d0 = d1 = 0 with carry set: no RAM cartridge.

Every unexpected exception goes through its own stub that writes `ORXC`, the
vector slot number (word) and 26 bytes of the stack frame to `$FFFFFFC0`, then
halts on a dark red screen. Read those 32 bytes in an emulator's memory viewer
to see what crashed and where.
