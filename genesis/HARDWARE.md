# Orion-CD-Bios: hardware requirements

What a Sega CD (Mega CD) boot ROM has to do, as written down from public
sources before and while writing the code. Each item says where it comes from
and where Orion-CD-Bios handles it.

## Sources

Only public material was used. No Sega ROM, BIOS file or other Sega binary was
read, disassembled, copied or used to build anything.

| Tag | Source | Used for |
|---|---|---|
| [MD] | Megadev, a Mega CD devkit (MIT): `docs/*.md`, `lib/main/*.def.h`, `lib/sub/*.def.h`, `lib/sub/sp_header.s`, `lib/cd_boot.s` — <https://github.com/drojaazu/megadev> | memory maps, system jump slots, sub-side BIOS function codes, main-side call table, SP header, disc header |
| [RD] | Retrodev Sega CD notes — <https://www.retrodev.com/segacd.html> | boot disc IDs, IP/SP load addresses, SP header, PCM chip mapping |
| [GX] | Genesis Plus GX source, `core/cd_hw/{scd,cdd,cdc,pcm}.c`, `core/mem68k.c` — <https://github.com/libretro/Genesis-Plus-GX> | how the gate array, CD drive (CDD), CD-ROM decoder (CDC) and PCM chip behave, as modelled by the emulator. Read as a description of the hardware; none of its code is used. |
| [PD] | PicoDrive source, `pico/media.c`, `platform/libretro/libretro.c` — <https://github.com/irixxxx/picodrive> | which boot ROM file names and disc checks the emulator uses (testing only) |
| [MDH] | General Mega Drive hardware knowledge (VDP mode 5 registers, PSG, Z80 bus, TMSS) as documented across the homebrew community | main CPU video and sound set-up |

## Requirements

### 1. Where the boot ROM sits and who runs it

- The boot ROM is 128 KB and is mapped at `$000000-$01FFFF` of the **main** CPU
  (Mega Drive 68000) when the console starts with no cartridge. The main CPU
  starts from its reset vectors at `$000000`. [MD main_bios.md, GX loadrom.c]
- The sub CPU (12.5 MHz 68000 in the CD unit) does **not** see the boot ROM.
  It starts from its vectors at the start of PRG-RAM (`$000000` on its side),
  so the main CPU has to copy a sub CPU program into PRG-RAM and then release
  the sub CPU from reset. [MD sub/memmap.def.h, GX scd.c, mem68k.c]
  *Note:* TASK.md says "the sub-CPU starts from the ROM". The public sources
  agree that only the main CPU runs from the ROM, so Orion follows them: the
  ROM carries the sub program and the main CPU loads it. (`src/main.s: sub_load`)
- Output size: exactly 131072 bytes, for a 27C1024 / 27C210 class socket. (`build.sh`)

### 2. Sub CPU start (main CPU side, gate array at `$A12000`)

- `$A12001`: bit 0 SRES (0 = sub CPU in reset, 1 = running), bit 1 SBRQ (bus
  request). Write `$02` and wait for bit 1 to read back before touching PRG-RAM;
  write `$01` to release the sub CPU (it resets on the 0 -> 1 edge of SRES). [GX mem68k.c]
- `$A12002`: PRG-RAM write protect (set to 0). `$A12003`: bits 7-6 select which
  128 KB bank of PRG-RAM appears at `$020000-$03FFFF`. [MD, GX]
- `$A12000` bit 0 (IFL2): writing 1 raises a level 2 interrupt on the sub CPU,
  if the sub CPU has enabled it. Disc software expects this once per frame from
  the main CPU's VBLANK handler. [GX mem68k.c, MD BIOS_COMM_SYNC notes]
- `$A1200E/F` flags and `$A12010-$A1202F` command/status words are the mailbox
  between the CPUs. (`src/hw.inc`: boot handshake codes)

### 3. Word RAM handoff

- Word RAM (256 KB) is at `$200000` (main, 2M mode) and `$080000` (sub, 2M mode).
  In 2M mode only one CPU owns it. Main writes DMNA (`$A12003` bit 1) to give it
  to the sub CPU; the sub CPU writes RET (`$FF8003` bit 0) to give it back. The
  main CPU sees RET at `$A12003` bit 0. [GX scd.c, mem68k.c, MD memmap]
- Orion: main gives Word RAM to the sub CPU at start; the sub CPU reads the boot
  sectors into it and returns it; the main CPU copies the IP out of it.

### 4. CD drive (CDD) interface

- `$FF8037` bit 2 (HOCK) starts communication with the drive. The gate array
  then raises a level 4 interrupt 75 times a second. [GX scd.c]
- Each interrupt: read 10 status nibbles from `$FF8038-$FF8041` (one nibble
  per byte; RS0 = drive status, RS1 = report type, RS9 = checksum) and write 10
  command nibbles to `$FF8042-$FF804B`. The write of `$FF804B` (the last
  nibble) sends the command. Checksum = NOT(sum of the first 9 nibbles) AND $F. [GX scd.c, cdd.c]
- Commands used: 0 status, 1 stop, 2 TOC report (sub-command in nibble 3:
  3 = disc length, 4 = first/last track, 5 = track start, track in nibbles 4-5),
  3 play from MSF (nibbles 2-7 = mm ss ff in BCD digits), 4 seek, 6 pause,
  7 resume, 8/9 scan, $C close tray, $D open tray. [GX cdd.c]
- Drive status values: 0 stopped, 1 playing, 2 seeking, 3 scanning, 4 paused,
  5 tray open, 9 reading TOC, $B no disc, $C end of disc. In a track-start
  reply, bit 3 of RS6 marks a data track. [GX cdd.h, cdd.c]
- LBA 0 is MSF 00:02:00 (LBA = (mm*60 + ss)*75 + ff - 150).

### 5. CD-ROM decoder (CDC, LC8951 type) interface

- `$FF8005` selects a CDC register, `$FF8007` reads/writes it (the address
  increments after each access). `$FF8004` bits 2-0 pick the destination for
  transfers (2 main CPU read, 3 sub CPU read, 4 PCM RAM, 5 PRG-RAM DMA,
  7 Word RAM DMA); bit 6 DSR (data ready), bit 7 EDT (transfer done).
  `$FF8008` is the data port for CPU reads, `$FF800A` the DMA address. [GX scd.c, cdc.c]
- Registers used: 1 IFCTRL (DECIEN, DOUTEN), 2/3 DBC (byte count - 1), 4/5 DAC
  (buffer address), 6 DTTRG (start), 7 DTACK (acknowledge), 8/9 WA, $A CTRL0
  (DECEN decode, WRRQ store), $B CTRL1, $C/$D PT; read side 4-7 HEAD0-3 (sector
  header mm ss ff mode), 8/9 PT (where the last sector was stored), $F STAT3
  (reading it acknowledges the decoder interrupt), $F write = reset. [GX cdc.c]
- With DECIEN set, each decoded sector raises a level 5 interrupt. Sector data
  sits in a 16 KB ring buffer at PT + 4 (2048 bytes of user data for mode 1). [GX cdc.c]
- Orion keeps at most 4 sectors in the buffer (it holds 6 of 2352 bytes),
  stops storing when the reader falls behind and seeks back to the next wanted
  sector, starting 3 sectors early and matching sector headers.
- *Unverified on hardware:* the CTRL0 (`$87`) and CTRL1 (`$E0`) bit choices
  for error correction and sync detection. The emulators ignore those bits.

### 6. Disc header check

- Sector 0 starts with `SEGADISCSYSTEM  ` or `SEGABOOTDISC    ` (the two IDs
  documented as bootable; `SEGADISC` and `SEGADATADISC` are not). [RD, MD cd_boot.s]
- `$30` IP offset, `$34` IP size; `$40` SP offset, `$44` SP size (big-endian
  longs). Usual values: IP at `$800` size `$800`, SP at `$1000`. [MD cd_boot.s, RD]
- The IP area starts at disc byte `$200`; the main CPU runs it from `$FF0000`.
  A 32 KB copy of the boot sectors from `$200` goes to `$FF0000`. [RD, MD boot.md]
- The SP is copied to PRG-RAM `$6000`. Its header: 11-byte name (`MAIN...`,
  or `...SYS`/`SUB`/`DAT` at byte 8), flag, version, type, next-module pointer,
  size, then at `$18` the offset of the entry table, which lists word offsets
  (from the table start) of init, main, INT2 and user routines, ended by 0. [MD sp_header.s, RD]
  *Conflict noted:* [RD] calls the entries longword offsets; [MD] (whose SP
  header is used by working homebrew) uses word offsets. Orion follows [MD].
- Retail discs start the IP with Sega's region security code, which calls the
  boot ROM's logo routine at `$000364` [MD bios.def.h]. Orion does not check
  for it and does not display any logo; `$000364` returns at once.

### 7. Fixed addresses disc software relies on

- Main CPU: stack at `$FFFD00`; jump slots `$FFFD00-$FFFDAD` (6-byte `jmp`,
  address at slot + 2): reset, level 6 (VBLANK) `$FFFD06`, level 4 (HBLANK)
  `$FFFD0C`, level 2 `$FFFD12`, TRAP #0-15, CHK, address error, divide by zero,
  TRAPV, line A, line F, privilege, trace, user VBLANK call `$FFFDA8`. [MD main/memmap.def.h]
- Main CPU call table at `$000280` (4-byte entries). [MD main_bios.md] See ENTRY_POINTS.md.
- Sub CPU: status area `$5E80` (CDSTAT), `$5EA0`-`$5EA6`; jump slots `$5F0A`
  SETJMPTBL, `$5F10` WAITVSYNC, `$5F16` BURAM, `$5F22` CDBIOS, `$5F28-$5F3A`
  USERCALL0-3, `$5F40-$5F70` exceptions, `$5F76-$5F9A` interrupt levels 1-7,
  `$5FA0-$5FFA` TRAP #0-15. SP loads at `$6000`. [MD sub/memmap.def.h, sub/bios.def.h]
- Sub interrupts: 1 graphics, 2 main CPU (IFL2), 3 timer, 4 CDD, 5 CDC,
  6 subcode; enabled by bits 1-6 of `$FF8033`. [MD, GX scd.c]

### 8. PCM chip (boot audio)

- RF5C164 (RF5C68 compatible): registers at odd addresses from `$FF0001`
  (register n at `$FF0001 + 2n`), 4 KB wave RAM window at `$FF2001` (odd
  bytes), 64 KB wave RAM in 16 banks. [RD, GX pcm.c]
- Registers: 0 ENV, 1 PAN (right nibble high, left low), 2/3 FD (step, 2048 =
  1:1 at 12.5 MHz / 384 = 32552 Hz), 4/5 loop address, 6 start page, 7 control
  (bit 7 chip on, bit 6 = 1 select channel / 0 select wave bank), 8 channel off
  bits (1 = off). Samples are 8-bit sign/magnitude (bit 7 set = positive);
  `$FF` marks the loop point. [GX pcm.c]
- Orion's boot sounds are synthesized by `gen_assets.py` (a bell at 14 kHz and
  the swell/hit at 12 kHz) and play on the PCM chip, driven by the sub CPU.

### 9. Main CPU console set-up

- VDP mode 5 registers, CRAM/VRAM/VSRAM clear, Z80 held in reset, PSG silenced. [MDH]
- TMSS consoles (Mega Drive / Genesis with a TMSS chip) only start software
  that has `SEGA` at `$100` and that writes `SEGA` to `$A14000` before using
  the VDP. [MDH] **Owner decision:** these are off in the default build
  (`TMSS=0`); `TMSS=1 ./build.sh` turns them on. See README.
