# Orion-CD-Bios: open issues and how to pick them up

Status as of 2026-12-07 (build `orion-cd-bios-v7.bin`; v6 plus the boot-sound sparkle).

All six test discs (Final Fight CD, Vay, Sonic CD, Road Avenger, Rebel Assault,
Dark Wizard) reach their intros or titles in Genesis Plus GX and PicoDrive, and
the test disc passes. Games still stop later on.

## Owner's play reports (2026-12-07, v6, Gens32 / RetroArch)
- Sonic CD (US): plays fine.
- Final Fight CD (EU): plays fine.
- Road Avenger (US): plays; not tried past level 1 (the game is hard).
- Vay (JP): plays to level 2 (opening scene, first fights, status screen), with
  graphics glitches, see below.

## Open: game-breaking

### Dark Wizard (US): game does not start after the story intro FMV
- Reported by the owner on real play. In automated runs (gpgx, full disc with
  audio tracks), everything up to the end of the story intro matches the real BIOS:
  title with logo, NEW GAME, Choose a ruler, Normal/Easy, Start Game, then the
  castle, funeral, wizard and prince scenes.
- Not yet reproduced past the end of the intro. Next step: run past the intro
  (presses below, then more START presses) on both BIOSes. Diff the sub CPU
  BIOS calls (CDB/BRM log) and the main BIOS calls (MBIOS log) where they part.
- Suspects, from what this game already uses: main BIOS stubs still left
  (`$2F4` PROCESS_ENTITIES, sprite helpers `$300`-`$30C`, `$364` Sega logo), BURAM
  calls when a new game is saved (BRMWRITE/BRMSERCH return values), and the
  CDCREAD/CDCTRN details. On the real BIOS, CDCTRN leaves d1.w = `$0800` and Orion
  leaves d1 unchanged. Also check CDCREAD's DMA destinations other than Final
  Fight's.

### Star Wars: Rebel Assault (US): hangs at the first space-combat briefing
- Reported by the owner: the first mission (flying the course) and the next
  (shooting enemies) play. Then comes the space-combat stage, where a pilot gives
  a spoken briefing. When he stops talking, the game hangs.
- Spoken lines are streamed CD audio or ADPCM through the PCM chip, so the hang
  likely sits at the end of a play/stream. Things to check:
  - CDBSTAT status after an audio track ends (play to stop/pause transitions,
    status `$0100` to `$0000`/`$0500`).
  - MSCPLAY1 or MSCPLAY end-of-track handling and the drive status the game polls for.
  - CDC DMA to PCM RAM (destination 4) and the transfer length.
  - Timer (level 3) or level 5 interrupts the game relies on.
- Reaching it needs real input (flying two missions), so capture the moment
  with a save state in an emulator, or add input scripting beyond START.

## Open: cosmetic
- Vay (JP): two glitches seen by the owner, both on the side panel:
  - Opening scene in Heineroa Castle: the empty party slots and the bar next
    to the level are solid pink, where they should be dark.
  - Status screen: the pink is gone, but a black rectangle covers the right
    edge of the screen, cutting off the window borders and part of the side panel.
  Both look like palette or layer problems. Likely suspects: LOAD_PAL / COPY_PAL
  timing (COPY_PAL now copies only when the update flag is set), PLANE_FILL /
  LOAD_MAP row width, the window plane. Next step: get to the same screen on
  the real J BIOS and diff CRAM and VRAM (`ORION_VDP_AT`).
- Sonic CD (US): attract-mode video window is black (the real BIOS shows a picture).
- `$364` (Sega logo) is a no-op by design. Games that call it get no logo.

## Test rig: planned improvements
Agreed with the owner to cut the testing needed per game:
1. BIOS self-test disc: extend `testdisc/` to call every BIOS routine with
   normal and edge-case inputs and save results (return values, registers,
   memory, VRAM). Run it on the real BIOS and on Orion and diff the results.
   This would have caught most of the Dark Wizard bugs without the game.
2. Unimplemented-call alarm: a debug Orion build where every stub records
   its call (for example in a RAM log the debug core prints), so any game run
   names the routines it needed.
3. Recorded play: the owner records RetroArch input once, then it is replayed
   on both BIOSes, timed from the game's start (first SP call) instead of
   power-on, since Orion boots sooner. Gets to late-game bugs (Rebel Assault's
   briefing) without manual play.
4. Automatic diff runner: one command that runs a disc on both BIOSes and
   reports the first difference (`tools/calls.py diff` does the comparing).
5. Done: the debug core is in `tools/gpgx-debug/` (build with its `build.sh`).

## How these were found (method)
Black-box comparison only: the same disc runs on Orion and on the owner's Model 1
BIOS dumps (kept privately, never committed) in the same core. Calls, registers and
memory are compared. BIOS code is never read or copied.

The debug build of Genesis Plus GX in `tools/gpgx-debug/` (one patch, all
features off unless their environment variables are set):
- Sub CPU BIOS call log (`ORION_CALLS=1`): every `$5F22` (CDB) / `$5F16` (BRM)
  entry with d0/d1/a0/a1, gate array memory mode and IEN. `ORION_WATCH=hex,...`
  and `ORION_WATCH_FROM=frame` log extra PCs.
- Main BIOS call log (`$280`-`$3AF` entries called from game code): `ORION_MB_FROM`.
- Dumps at a frame: PRG-RAM (`ORION_DUMP_AT`), VRAM/CRAM/VSRAM/registers
  (`ORION_VDP_AT`), 2M Word RAM (`ORION_WRAM_AT`).
- Per-frame sub CPU profile (instructions in BIOS vs game): `ORION_PROF_FROM/TO`.
- gpgx poll-detection stops (which gate array register the sub CPU waits on).

`tools/lr.py --press FROM-TO:ID` holds a pad button (START = 3).
- Real BIOS runs need START at frame ~400 to leave the BIOS menu, and run about
  480-570 frames behind Orion. Match screens, not frame numbers.
- Dark Wizard on Orion: START at 1300, 1800, 3000 (NEW GAME), 4300, 4800, 5450
  (Start Game) reaches the story intro. Use the full cue with all 12 tracks:
  data-track-only images make MSCPLAYR wait forever on the title.

## Lessons worth keeping
- The register names and arguments in megadev are reliable. Details they leave
  out (write code added by DMA_XFER, header in host-read transfers, plane width at
  `$FFFE2E`) showed up only by diffing memory against the real BIOS.
- Speed matters: a CPU copy instead of DMA halved Dark Wizard's animation rate and
  lost frames. Prefer the hardware path the real BIOS would use.
- Every fix to a shared path (CDC, DMA, palette) needs the full six-game run in
  both cores. The CDCREAD header change broke Final Fight until it was limited to
  host-read destinations.
