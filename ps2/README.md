# Orion PS2 BIOS (work in progress)

A free replacement BIOS for the PlayStation 2, made for PCSX2. It boots to
the Orion screen (the constellation lights up star by star with chimes,
ORION lands, orion.frjoga.com appears) and then starts the disc in the
drive. It holds no Sony code.

| | |
|---|---|
| File | `orion-ps2-bios.bin` (4 MB) |
| Tested in | PCSX2 (libretro core), software renderer |
| Status | Boots homebrew discs, fast boot and full boot. Commercial games: some run, others hang or crash |

## What works

- EE kernel: threads, semaphores, interrupt and DMA handlers, alarms, the
  syscall table where ps2sdk and games look for it, GS video modes, SIF DMA,
  ExecPS2 / LoadExecPS2 / Exit.
- EELOAD, laid out the way PCSX2 expects, so PCSX2's fast boot starts the
  disc straight away.
- The IOP boots ps2sdk's open modules (SYSMEM, LOADCORE, thread manager,
  I/O manager, SIF, LOADFILE, CDVDMAN, CDVDFSV, FILEIO, ...).
- SIF RPC between the two CPUs, loading programs from disc, IOP reboots
  (`SifIopReset`), including the update reboot games use to load their own
  module image (`rom0:UDNL cdrom0:\...IOPRP*.IMG`), and loading modules from
  the ROM (SIO2MAN, PADMAN, MCMAN, MCSERV, LIBSD).
- OSDSYS: the Orion boot screen with its sound, then it reads SYSTEM.CNF and
  boots the disc. PlayStation 1 discs are not supported.
- Region and language: when the boot screen has played it asks for the
  console region (Auto from the disc's serial, USA, Europe, Japan, Asia) and
  the language (↑↓ choose, ←→ change, ✕ or START boots; it goes on by itself
  after 10 seconds). Games see the choice in GetOsdConfigParam (language, time
  zone) and in rom0:ROMVER's region letter: the EE sets one of the top four
  SIF MSFLG bits, ROMDRV then serves ROMVER_A/_E/_J/_H, and the boot screen's
  sound module clears the bits the next time it starts. Emulator fast boot
  skips the boot screen and so the menu (the defaults stay: USA ROMVER).
- Memory cards: after the boot screen, an unformatted card in either slot
  is offered for formatting (✕ formats, ○ skips; with no answer it is
  formatted after 10 seconds, as an unformatted card holds nothing).
- Memory card screen: hold SELECT while the boot screen plays (or press it
  in the region menu or while waiting for a disc); it also opens by itself
  when there is no disc. It lists the saves on each card (title from the
  save's icon.sys, size, date) and copies, moves or deletes them, or formats
  a card (asked twice). Saves a game marked copy-protected are not copied.
  Titles are shown in ASCII; Japanese characters show as `?`.
- The kernel patches program libraries install at start-up (the alarm
  patch: SetAlarm at 0xFC-0xFF, the TIM3 handler slot 0x12C and the
  user-mode callback return through syscall 8).
- Runs on PCSX2 2.x (tested on 2.8.2) as well as the LRPS2 test core.
- Update reboots (`rom0:UDNL <image>`) boot only what UDNL needs to read the
  image: the modules that talk to the EE (SIF, CDVDFSV, LOADFILE, FILEIO,
  ...) wait for the final boot, so a game that calls the CD library again
  right after asking for the reboot waits for the real IOP, as on hardware.
- Kernel behaviour checked against two open references, Play! (an
  emulator with its own high-level PS2 kernel, BSD licence) and fps2bios
  (a study of the original kernel): removing an interrupt or DMA handler
  returns how many are left (libraries switch the interrupt off at 0),
  SetVSyncFlag writes its flag once, at the next vblank, errors are -1, the
  main stack ends 4 KB below the top of memory, argv[argc] is NULL, a
  deleted thread reads as status 0, freed semaphore ids are reused first,
  and LoadExecPS2 accepts a path with no device (the disc). No code was
  taken from either; they were read for behaviour only.

## Reading the log

With PCSX2's EE and IOP console logging on, the BIOS reports what it is
doing: `# kernel:` lines name each program start (ExecPS2, LoadExecPS2),
video mode change (SetGsCrt), interrupt and DMA handler install or removal,
kernel patch, and the first call to any syscall it does not implement
(with the caller's address); an EE exception it cannot handle prints the
registers. `# OSDSYS:` lines follow the boot screen and memory cards.
On the IOP side, `# secrman: card N auth ok/FAILED` reports each
memory card authentication (games' own card drivers go through it too) with
the last step it reached, and `# sifrpc: EE wants RPC server 0x...` names a
server the EE tried to reach before any module registered it. A few of these
at start-up are normal; one that is the last line before a hang points at a
module the game is waiting for. `# threadman: thread ... has bad saved
registers` means a thread record was overwritten; the IOP stops there.
`# IOP exception N at ...` reports a crash on the IOP (where ps2sdk's
EXCEPMAN used to loop silently), with the code, address, bad address and
return address.

For hangs that are not crashes, build with `ORION_DEBUG=1 ./build.sh`.
It also writes `orion-ps2-bios-debug.bin`, which prints
`# IOP heartbeat N: ...` every 5 seconds. `idle (all threads waiting)`
means the IOP is waiting for something (the EE, a disc read, an
interrupt). `pc X in MODULE+OFFSET` means it is busy there. The same
address over and over is a loop.

Homebrew ELFs can be wrapped into a test disc with
`tools/elf2iso.sh program.elf out.iso`.

## Still to do

- Commercial games: early reports on PCSX2 2.8 show several start and
  reach their menus' loading stages; others still crash or hang. They use
  kernel calls and module functions this BIOS may not have yet.
- PS2 CD-ROM (blue-bottom) discs: only DVD images boot so far.
- No full browser: no audio CD or DVD playback, clock or system settings
  beyond the region and language menu. The memory card screen lists saves
  as text (no 3D icons) and shows Japanese titles as `?`.

## Using it

Put `orion-ps2-bios.bin` in PCSX2's `bios` folder and select it. PCSX2
reports the region as USA.

## How it is built

| Part | What it is |
|---|---|
| `reset/` | Code at 0xBFC00000 shared by both CPUs; tables IOP reboots read at ROM+0x2000 |
| `ee/kernel/` | The EE kernel |
| `ee/eeload/` | EELOAD: loads programs from ROM or through the IOP |
| `ee/osdsys/` | OSDSYS: the Orion screen (GS) and disc boot; `gen_osd.py` makes its pictures |
| `ee/lib/` | The parts of ps2sdk's EE library the BIOS programs use, built freestanding |
| `iop/iopboot/` | IOPBOOT: loads SYSMEM and LOADCORE and hands LOADCORE the module list |
| `iop/IOPBTCONF`, `iop/modules.txt` | The IOP boot list and which ps2sdk module each ROM file is |
| `iop/orionsnd/` | ORIONSND: plays the boot sound; `gen_sound.py` renders and encodes it |
| `patches/ps2sdk-orion-fixes.patch` | Fixes to ps2sdk's IOP modules this BIOS needs (see below) |
| `tools/` | ROM packer is `mkrom.py`; also an ISO builder, an SPU2 ADPCM encoder, IOP RAM dump readers, and `modscan.py`/`modcmp.py`, which list the IOP library imports in your own game discs and report any the ROM can't satisfy (names and numbers only; nothing is extracted) |
| `test/disc/` | A synthetic test disc: boots, reboots the IOP, loads modules, reboots into its own IOPRP image (`test/ioprp/`), paints the screen green |

You need the ps2dev toolchains (`mips64r5900el-ps2-elf-*` for the EE,
`mipsel-none-elf-*` for the IOP), ps2sdk's source, Python 3 with numpy and
Pillow, and the Montserrat font.

```sh
cd ps2sdk
git apply /path/to/ps2/patches/ps2sdk-orion-fixes.patch
make -C tools && make -C iop          # srxfixup and the IOP modules
export PS2SDKSRC=$PWD PATH=$PWD/tools/srxfixup/bin:$PATH
cd /path/to/ps2 && ./build.sh         # writes orion-ps2-bios.bin
```

`ORION_DEBUG=1 ./build.sh` also writes the heartbeat ROM (see Reading the log).
`run.sh` runs the ROM headless in a libretro PCSX2 core for testing;
`test/disc/build.sh` builds the test disc.

### The ps2sdk fixes

ps2sdk's reimplementations of the Sony IOP modules have not run as a whole
boot before, and a few of them had bugs that only show up then:

- LOADCORE: scanned for import tables through the wrong pointer, cleared
  free memory four times past its end, never gave THREADMAN's last boot
  callback the "no next callback" it waits for, kept overwriting its first
  boot mode entry, and left its copy of the reboot command and module list
  outside the stack area it protects.
- SYSMEM: never added a new block table when the first one filled up.
- INTRMAN: read the DMA interrupt flags from the wrong bits.
- INTRMAN (debug builds only, `ORION_WATCHDOG`): the IOP heartbeat.
- MODLOAD: treated a successful file read as a failure.
- SECRMAN: the MechaCon step 0x86 of card authentication treated success
  as failure, so no memory card ever authenticated (games saw no card).
- TIMRMAN: SetupHardTimer rejected prescale 1, StartHardTimer refused
  timers that had been set up (inverted check), 32-bit compare values
  skipped timer 3, StopHardTimer and SetOverflowHandler left interrupts
  disabled, and FreeHardTimer reset the timer only while it still had users.
- THREADMAN: WaitEventFlag stored the wait bits where the wait mode
  belongs, so a WEF_OR wait on several bits behaved as WEF_AND (and
  WEF_CLEAR followed bit 4 of the bits). The controller driver's threads
  hung after their first transfers: no buttons in the boot screen, and
  "padman: *** VBLANK OVERLAP ***" with a black screen in games.
- THREADMAN: SetEventFlag, when it woke exactly one waiting thread,
  started whatever its loop variable pointed at afterwards rather than that
  thread; once the loop had run to the end that was the event flag itself,
  run as a thread. This crashed the IOP whenever a module was loaded from
  the disc (a thread waiting on a CD driver event, set by another thread).
- LOADCORE: the boot stack it reserves now has 16 KB of room below the
  deepest point at reservation time (was 2 KB); an update reboot runs UDNL
  from that stack.
- CDVDMAN: sceCdInit waits for a command already running before it
  re-initialises the drive (it used to do it under a read in flight, and
  the drive stayed busy until the 15 s "Read Time Out").
- LOADFILE: when a program segment started inside data already read into
  the other half of its double buffer, it sent the wrong memory to the EE
  (programs with a small first segment loaded as garbage).
- CDVDMAN: read command results with an inverted check, called the read
  callback without its argument, inverted the read error check, and
  mis-split paths into directories.
- IGREETING: compared pointers instead of names when searching the ROM.
- STDIO: given a newer version so it replaces SYSCLIB's placeholder.
- LOADCORE: RegisterModule appended modules instead of keeping the list
  sorted by address, and ReleaseModule could not unlink the first entry
  (Gran Turismo 3's memory-clear module then hung the boot).
- ROMDRV: serves `ROMVER` from ROMVER_A/E/J/H, as picked by the region
  menu (not a fix; it's how the region choice reaches the games).
- STDIO: printf printed a buffer twice when the `\r` it adds before a
  newline filled it.
- SYSCLIB: `%p` prints like `%x`, as the original library does.
- SYSCLIB: strtol/strtoul come from ps2sdk's own code; the alternative
  ps2sdk builds by default is Apple Public Source License code.
- THREADMAN, CDVDFSV: their start-up banners named Sony; they now name
  ps2sdk and Orion.
- THREADMAN: CreateThread refuses TH_NO_FILLSTACK, TH_CLEAR_STACK and
  priority 0, like the ROM thread manager.
- THREADMAN: message boxes never handed a message to a thread already
  waiting in ReceiveMbx (the waiter wasn't counted), and the first message
  sent to an empty box got a garbage link while address 0 was overwritten
  (the empty check came after a read the compiler took as proof the box
  wasn't empty).

The PS2 autotests kernel suites
([ps2autotests](https://github.com/unknownbrackets/ps2autotests), expected
results recorded on hardware) all pass: 10 EE and 16 IOP tests. They run
from disc images built around each test; nothing from that project is part
of this repository.

## Licenses

The Orion code is MIT licensed (`LICENSE`). The IOP modules and the EE
library code come from ps2sdk, Academic Free License 2.0 (`PS2SDK-LICENSE.txt`);
IOPBOOT's module loader is adapted from ps2sdk's UDNL. The wordmark and URL
are rendered from Montserrat (SIL Open Font License, `MONTSERRAT-OFL.txt`).
`THIRD-PARTY-NOTICES.txt` collects every notice that has to travel with the
ROM, including the BSD, MIT and newlib code inside ps2sdk's SYSCLIB.

The only Sony name left in the ROM is the memory card format's own
signature ("Sony PS2 Memory Card Format"), which cards must carry to be
recognised.

## Trademarks

Orion is an independent project, not affiliated with, endorsed by or
sponsored by Sony Interactive Entertainment. PlayStation and PS2 are
trademarks of Sony Interactive Entertainment Inc., used here only to say
which console this BIOS is made for. The ROM contains no Sony code and no
game data.
