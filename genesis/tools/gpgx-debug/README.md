# Orion debug build of Genesis Plus GX

A Genesis Plus GX libretro core with logging and memory-dump hooks, used to
compare Orion-CD-Bios with a real BIOS (black box: what each one does, not
how the real one is written). Every hook is off unless its environment
variable is set; with none set, the core behaves like the stock one (checked:
identical screenshots).

## Files

| File | What it is |
|---|---|
| `orion_debug.h` | All hook code. Included by `libretro/libretro.c`. |
| `orion-debug.patch` | 26 lines added to gpgx: the include and a call per frame in `libretro.c`, a hook per instruction in the main and sub 68000 cores, one in the sub CPU poll detection (`core/cd_hw/scd.c`) |
| `build.sh` | Clones gpgx at the tested commit, applies the patch, builds `genesis_plus_gx_orion_debug.so` |

Tested against libretro/Genesis-Plus-GX commit `51348f6`
(2026-12-07). For a newer gpgx, the patch may need its context updated. The
hook points are named in comments in the patch.

## Build

```
./build.sh            # clones into ./work, writes ./genesis_plus_gx_orion_debug.so
```

Needs git, make and a C compiler (Linux). A Windows build should work with
MSYS2 the same way, but has not been tried.

## Use

Run with `tools/lr.py` (or any libretro frontend) and save stderr:

```
ORION_CALLS=1 python3 ../lr.py genesis_plus_gx_orion_debug.so BIOS.bin out \
    --content game.cue --frames 3000 --press 400-410:3 2> run.log
python3 ../calls.py seq run.log
```

The variables are listed at the top of `orion_debug.h`. In short:

| Variable | Output |
|---|---|
| `ORION_STATUS=N` | every N frames: CPU PCs, comm flags and words (`STATUS`) |
| `ORION_CALLS=1` | sub CPU calls to `$5F22` CDBIOS (`CDB`) and `$5F16` BURAM (`BRM`) |
| `ORION_WATCH=hex,..` (`_FROM`, `_MAX`) | entries to chosen sub CPU addresses (`WCH`) |
| `ORION_MB_FROM=frame` (`ORION_MB_MAX`) | main BIOS calls `$280-$3AF` made by the game (`MBIOS`) |
| `ORION_PROF_FROM` / `_TO` | sub CPU instructions per frame, BIOS vs all (`PROF`) |
| `ORION_STOPS=1` | sub CPU stopped by gpgx poll detection (`STOP`) |
| `ORION_RING_PC=hex` (`_HIT`, `_LEN`) | recent main CPU PCs when an address is reached (`RING`) |
| `ORION_DUMP_AT` / `ORION_VDP_AT` / `ORION_WRAM_AT` | PRG-RAM / VDP / Word RAM dumps at a frame, in `ORION_DUMP_DIR` |

`tools/calls.py diff ORION.log REAL.log --from-a F --from-b F` finds the first
call where two runs part. Real BIOS runs start several hundred frames later
than Orion's, so it lines them up by call order, not frame number.

## License

`orion_debug.h`, `build.sh` and this README are part of Orion-BIOS (MIT). The
patch modifies Genesis Plus GX, and a core built with it is a Genesis Plus GX
build under that project's own license (non-commercial). Do not ship it with
Orion releases; it is a development tool.
