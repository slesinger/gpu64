# C64U pack cache: getting a game's data onto gpu64

2026-11-28. Status: built and PC-verified (runsim `--c64u`), not yet on the
bench. Code: `sdk/gpu64_pack.inc` (C64 side), `Source/Firmware/gpu64_level.cpp`
(`cacheLookup` / `cacheReceive` / `cacheCommit`, `packPath`), opcode
`PACK_CACHE` $19 in `gpu64_3d.h`, the stamp in `tools/pack_levels.py`.
Model: `tools/prgsim/c64u.py` (the C64U's REU), `gpu64class1.py`
(`c1_pack_cache`).

## The requirement

- Original C64 + RAD: the game is `quake.prg` + `quake.reu` side by side on
  the RAD SD card. gpu64 reads it there (`LOAD_PACK`, the folder of
  `radLaunchPRGFile`). Unchanged by this design.
- C64 Ultimate + RAD: the Pi's SD card is only for firmware. The player
  keeps `quake.d64` + `quake.reu` side by side on the C64U's SD or USB.
- Stupid simple. Cache the data on the RAD card so it is copied once.

## The design: the player loads the .reu into the C64U's REU

gpu64 has no path to the C64U's storage; the C64U's own REU is the one thing
both the player and the C64 can reach. So, the first time, the player loads
`quake.reu` into the REU from the C64U's file browser, mounts the `.d64`
and starts the game. The game:

1. `PACK_CACHE QUERY`: `RESULT` 2 = C64 Ultimate (1 = original C64, go
   straight to `LOAD_PACK`).
2. Checks the REU answers: writes `$55`/`$AA` to `$DF04`/`$DF05` and reads
   them back.
3. DMAs the 32-byte stamp from REU `$000F00` and checks magic and name.
4. `LOOKUP` with name + the stamp's size and hash (or size `$FFFFFFFF` when
   the REU does not hold this file: "any copy of this name").
   `HIT`: `LOAD_PACK` reads `SD:CACHE/<name>`. `MISS`: copy. `NONE`:
   `GPU_PACK_NO_REU` if the registers did not answer, else
   `GPU_PACK_NOT_IN_REU`.
5. Copy: the REU's DMA (`$DF01` = `$91`) moves 4 KB pieces into C64 RAM,
   `PACK_CACHE RECEIVE` has gpu64 read each piece twice and keep it when
   both reads agree, then `COMMIT` writes `SD:CACHE/<name>` and
   `<base>.KEY` (size + hash) in 512 KB slices.

Later starts `HIT` whatever the REU holds, so the REU step is once per game
version. Loading a new version into the REU gives a different hash: `MISS`,
copied again.

This replaced a first build (same day) in which the C64 found the `.reu`
next to the mounted `.d64` itself: UCI DOS `LOAD_REU`, with the `.d64`'s
folder asked of the C64U's REST API (`GET /v1/drives`) over the UCI network
target's loopback. It worked in the model but needed the Command Interface,
the Web Remote Control Service and no network password, ~0.9 KB more C64
code, and rested on two C64U behaviours nobody had seen on hardware. The
user judged one manual step simpler than three settings.

## The stamp

32 bytes at file offset `$0F00`: free in every level pack (the G64P
directory ends by `$90`, levels start at 4 KB).

| Offset | Contents |
|---|---|
| +0 | `G64N` |
| +4 | name[12], 8.3, capitals, zero padded |
| +16 | u32 file size |
| +20 | u32 FNV-1a of the whole file with these 32 bytes zeroed |
| +24 | 8 zero bytes |

Why a stamp: the REU has no file name or size, and an REU full of something
else (another game, a previous program's data) must not be mistaken for the
file. The name check catches the wrong game; the size + hash pair is the
cache key, so a new version is always recopied. Computing a hash on the C64
was rejected (14 MB through the 6510); the build computes it once.
`pack_levels.py` stamps every pack it writes; `--stamp FILE` restamps
anything else and refuses if `$0F00-$0F1F` is in use.

## Verified before it is written

`COMMIT` re-hashes what arrived (the received bytes are in gpu64's REU
space) before the first card write: the stamp must be there with the size
and hash the `LOOKUP` named, and the FNV must match. Otherwise `BAD_ARGS`,
the copy is forgotten, and nothing reaches the card. The SDK retries the
whole copy once more, then reports `NOT_IN_REU` ("load it again"). This
catches a file changed after stamping, an REU that lost bits, and anything
the double-read missed. The hash runs once per copy (about 14 MB of FNV on
the Pi, with the C64 halted under a class 1 dispatch: no bus deadline).

## Why PACK_CACHE is checked, not just keyed

Each `RECEIVE` writes into REU space and `COMMIT` writes the SD card. A
phantom (bus-garbled) `PACK_CACHE` must never run, so the opcode refuses
anything without the per-command check (`ARG15` = `$D0|10`). Pieces must
arrive in order (an offset past what was received is `BAD_ARGS`, a repeat is
harmless), so a retry after a lost answer cannot leave a hole.

The bus cost is per copy, never per frame: nothing in the decode or polling
paths changed.

## C64-side constraints

- Staging is 4 KB at `GPU_PACK_STAGE` (default `$E000`, under the KERNAL;
  `$01` = `$35` and `SEI` only while the copy runs, `$FFFA` pointed at an
  RTI). Quake reuses its logo bitmap there.
- The hook runs with the caller's `$01` and I flag, so a game can print
  progress through the KERNAL-free `dmText`.

## Open (bench)

- Does the C64U's file browser load a `.reu` into the REU, leaving the
  cartridge port on, and do the REU's contents survive the `.d64` mount and
  the LOAD/RUN?
- Copy time for 14 MB on hardware (the model says about a minute of bus
  traffic).
