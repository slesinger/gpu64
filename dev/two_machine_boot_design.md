# Two machines, one cartridge: auto-detect and LOAD_PACK

Decided 2026-11-28. The cartridge has to "just work" in two setups, with no
menu and no rad.cfg edits:

1. **Original C64 + gpu64.** RAD emulates a 16 MB REU at `$DF00-$DF0A`, plus
   the gpu64 port at `$DFD8-$DFDE`.
2. **C64 Ultimate + gpu64.** The C64U's own REU is the REU. The cartridge
   is gpu64 only and never decodes, drives or acts on `$DF00-$DF0A`.

The bench session that prompted this found the firmware sitting in RAD's
pre-REU idle wait, because rad.cfg had no `STARTUP REU` line. That made
every test fail. On a C64U there is no usable RAD menu, so selecting a .reu
there was never possible anyway.

## Detection: `gpu64_detectMachine()` (rad_reu.cpp)

This runs once at boot, before `reuUsingPolling()`. It samples the bus the
same way `gpu64_mirrorIdleLoop()` does and never holds it.

- A **real C64** shows the IRQ vector fetch on the cartridge bus as a
  `$FFFE` read followed by a `$FFFF` read, sixty times a second.
- A **C64U** never shows that pair. Its bus bridge shows lone `$FFFF`
  reads on roughly 80% of the sampled cycles instead. This is the C64U IO2
  sniffer finding.

The decision is made per window of a quarter second:

- Windows with CPU_RESET asserted, or with 1000 or fewer passes, are
  skipped.
- 3 or more pairs → C64.
- No pairs, with lone reads on at least a quarter of the passes, in two
  windows in a row → C64U.
- Still undecided after 10 s → C64. This is the safe side: an original C64
  with the REU off loses nothing gpu64 needs.

rad.cfg `MACHINE AUTO|C64|C64U` overrides the detection.

What the result does (rad_main.cpp):

- **C64U:**
  - `reu.regsOff = 1`. It gates the REU command trigger, the register write,
    the register read and the button. It lives in REUSTATE's first cache
    line, on paths the gpu64 port never takes, so no per-write work is added
    to either decode path.
  - The REU starts at 16 MB.
  - No READY wait and no injected message.
- **C64:**
  - The `STARTUP REU` 16 MB default applies when rad.cfg names none.

The polling loop grew past its i-cache window: it measured 0x28c4 before
these gates and 0x2900 with them. `GPU64_POLL_IPL_WINDOW` went from 0x2800
to 0x2c00 and the preload from 10K to 11K.

## LOAD_PACK ($18)

The C64 program names its data file. gpu64 reads `SD:REU/<name>` off its own
card into `reuMemory`, which is the buffer RAD's image selection used to
fill. Everything that already reads a pack (`LOAD_LEVEL`, `LEVEL_PICTURE`)
or REU space (`SPACE_REU` descriptors) works unchanged on both machines. The
firmware stays game-agnostic: the name comes from the program.

- **Arguments:** an 8.3 name, zero padded, in ARG0-11. The name may use
  A-Z, a-z, 0-9, `_` and `-`, with at most one dot.
- **Keyed** ($A5 in ARG15): it overwrites REU space.
- **BUSY** while the loop runs.
- **One 512 KB slice per call.** The file is mounted, opened, sought, read
  and closed on every call, so no FatFs state outlives a dispatch. RESULT
  is the percent done, 0-99. On the last slice it is `$FF`, and the level
  slots are filled if the file is a G64P pack.
- **Idempotent.** A running FNV-1a covers everything read. A same-name
  call after DONE re-hashes `reuMemory[0..size)` and answers `$FF` if the
  hash matches. If it doesn't, the load starts over. So a program may call
  it on every return to its title without paying 14 MB again.
- **A level in progress is aborted** only if a slice was actually written.

`sdk/gpu64_pack.inc`, `gpuLoadPack`, is the C64 side:

- It accepts DONE only when two calls in a row answer it. A missed read
  returns the last bus value, which is often `$FF`.
- It reads RESULT until two reads agree.
- It retries BAD_ARGS and ARG_COUNT up to 4 times in all.
- It calls a patchable progress hook.

It is a separate include, not part of gpu64_rt.inc, because Quake's main
block is full. Quake places it at `PM_COL`.

The PC model is `tools/prgsim/gpu64class1.py`, `c1_load_pack`. runsim reads
files from the PRG's own folder and from `--sd=DIR`. With `--reu`,
`--level` or `--level2` the pack counts as preloaded and LOAD_PACK answers
DONE straight away.

## The C64U settings

`docs/guide/c64u-gpu64.json` is the minimal set, applied with
`POST /v1/configs`:

- Cartridge Preference **Manual**.
- Bus Sharing I/O2 Both.
- REU Enabled, 16 MB.

Preference External was the first choice and is wrong. In the Ultimate
firmware (`C64::ConfigureU64SystemBus`, c64.cc) External sets
`internal = 0, external = 15`: the whole bus goes to the cartridge and the
C64U's own REU and Command Interface disappear (bench 2026-11-28: `$DF00`
read `FF`, an REU stash/fetch moved nothing). Only Manual reads the four
Bus Sharing items, and with I/O2 Both the C64U's REU and gpu64's port answer
side by side.

The Ultimate firmware documents no .cfg text format, so JSON over REST is
the only file-based route.

## The C64U's Run disconnects the cartridge

Bench 2026-11-28. Every program started with `runners:run_prg` (the menu's
*Run* is the same `C64_Subsys::dma_load`) ran with gpu64 cut off: CPU reads
of the port 0/256, no command acknowledged, even the C64U's own memory
reader got floating-bus bytes. `dma_load` starts the internal boot cart via
`start_cartridge(&boot_cart)`, which on a U64-class machine sets
`C64_BUS_EXTERNAL = 0`; `restoreCart()` then only calls
`set_cartridge(NULL)`, which never re-runs `ConfigureU64SystemBus()`. The
comment there expects the reset interrupt (`ResetInterruptHandlerU64`) to
restore it; a REST `machine:reset` does not. A config POST or a power cycle
does.

Nothing on the gpu64 side can switch the C64U's port back on. The guide
tells users to mount the .d64 and LOAD/RUN, which goes through the drive
emulation and leaves the port alone (bench: test_system 45/46 that way).
Bench automation loads PRGs with `machine:writemem` plus a typed `RUN`.

## LOAD_PACK on hardware (C64U, 2026-11-28)

- Works: quake.reu cold in about 12 s, stunts.reu in under 5 s.
- The first port read after a slice misses (ERRCODE `FF`, every later
  sample good, the CPU properly halted across the slice). `gpuLoadPack`
  believed it and gave up after four slices. It now takes ERRCODE when two
  reads agree. Suspect on the firmware side: the post-dispatch re-warm
  (`gpu64_apiWarmPollingLoop`) does not touch REUSTATE, whose
  `WAIT_CYCLE_*` the read path needs, and a 512 KB slice evicts all of L2.
  Not yet changed.
- A C64U reset does not reset gpu64, so a scene loop left running by the
  previous program made `LOAD_PACK` answer BUSY. `gpuLoadPack` now sends a
  keyed `LOOP_STOP` on BUSY and retries.

## Power-on order (2026-11-29)

Bench: C64U first, then the cartridge works. Cartridge first, then the
C64U: both screens go black until reset is pressed (this was src:b5399fb5).
Tracker 89c/89d fixed the same thing in the idle loop (an automatic reset
after 6 s with no IRQ and no paint). The 2026-11-28 boot goes straight into
REU emulation and never reaches that loop, so the recovery was lost. A
single blind pulse 2.8 s after the C64U's clock appears did not recover it.

`CRAD::Run()` now:
- leaves every port line alone (no `gpioInit()`, no reset) until
  `checkIfMachineRunning()` has seen the clock. Driving lines into an
  unpowered C64U was one suspect;
- releases `RESET_OUT` (GPIO 8) to input first thing in `Initialize()`.
  RAD's `config.txt` has `gpio=8=op,dh`, so the Pi's boot firmware drives
  the C64 reset line high from power-on. The old early `gpioInit()` undid
  that; with `gpioInit()` deferred the pin would have pushed 3.3 V against
  the C64U's reset circuit for its whole power-up. That leaves only the
  Pi's own boot (before the kernel starts) driving it;
- gives a late machine ~2.8 s to settle;
- detects the machine before any reset pulse, and pulses only an original
  C64 (late or not). A C64U boots its own KERNAL and cartridge: bench on
  src:17676324 showed the pulse throwing its Retro Replay start-up screen
  away (C64U first, then gpu64, landed at BASIC);
- runs `gpu64_superviseLateC64U()` for a late C64U. It reads the jiffy
  clock `$A2` over DMA every 50 ms. Two changes within 6 s means it is
  running; otherwise it pulses reset and looks again, at most twice. The
  boot log says `late C64U: N reset(s)`.

The DMA peek opens its hold without rule 7's confirmation. That is
acceptable only on the C64U (tracker 89b/89d) and is why the function is
C64U-only.

### Power-cycling the C64U under a running gpu64

Bench on src:17676324: gpu64 and C64U running, C64U switched off and on,
both screens stay black and reset has to be pressed twice. The loop's
dead-clock branch showed the holding screen but left every port line
driven (DMA, GAME, OE, latches, the data bus) into the unpowered machine,
and on the clock's return only re-ran `gpu64_apiFullReset()`.

Now the dead-clock entry calls `gpioRelease()` (every output back to input,
the same state as before `gpioInit()` at boot) first. On the clock's return
`gpu64_portReturn()` treats it as a fresh late start: ~2.8 s settle,
`gpioInit()`, `gpu64_superviseLateC64U()` on a C64U, then `resetREU()`.
The last one is needed because the machine's own power-on reset happened
while the loop was waiting, so the reset branch that normally re-arms the
mirror and clears `gpu64ApiActive` never saw it. A breadbin powers the
cartridge, so it never reaches this path with RAD alive.

Second bench round on src:0a918c6a: still two black screens and two reset
presses. Unknown which step fails, so src:7401bac2:
- draws the return's timeline under the holding screen's "WAITING FOR C64"
  (C64 OFF #n, CLOCK BACK, PORT ON, BUS: C64U, JIFFY RUNS / JIFFY DEAD,
  RESET n, WAITING FOR A SCREEN, each with seconds since the clock came
  back), so one bench photo says how far it got;
- adds the passive `gpu64_detectMachine()` wait that `CRAD::Run()` has
  between `gpioInit()` and the jiffy check. The first version went straight
  into DMA peeks and possibly reset pulses while the C64U might still be
  booting;
- widens the jiffy window to 10 s.

The Retro Replay menu was not mirrored either, for an unrelated reason: a
freshly booted C64U holds CLK out (`$DD00` = `$97`), and the idle test
demanded bit 4 = 0. The test is now ATN and DATA out off with DATA in high,
`($DD00 & $A8) == $80`.

Third bench round on src:7401bac2: switching the C64U off left the last
READY. screen on HDMI. No holding screen, no timeline: the dead clock was
never detected. The detector only bounded the wait for the VIC half, so it
caught PHI2 stuck HIGH. On a switched-off C64U PHI2 reads LOW (the pin has
no pull and the C64U's port drivers are unpowered), so the loop fell
through that wait and spun forever in the unbounded `WAIT_FOR_CPU_HALFCYCLE`
at the precision anchor. When the C64U came back, the loop simply resumed
with every port line still driven, and none of the return path ran. That
is also why the earlier rounds' fixes changed nothing.

src:f2e9f0e3 bounds the anchor wait too. The PHI2 test comes first in the
loop body, so the compiled exit path is still `ldr`/`tbz`/`mrs pmccntr`,
the same instructions as the macro. The way back no longer trusts a level:
`gpu64_clockRunning()` counts rising PHI2 edges over two 2 ms windows and
wants 1500-2400 in both (PAL 1970, NTSC 2045).

Residual exposure: the mirror's snapshot holds the bus for ~2 ms per tick
with unbounded waits inside the DMA macros. If the power goes off inside
one (~3% of ticks at the prompt), the loop resumes inside it when the
clock returns, and no return path runs.

## Open

- Power-on order and power-cycling the C64U both work since src:f2e9f0e3
  (bench 2026-11-29: C64 OFF #1, timeline, then the RR menu on the mirror,
  with no reset presses).
  The timeline lines were diagnostics and were removed afterwards (src:d8bc78b7);
  the holding screen is back to "GPU64 / WAITING FOR C64". The boot log now
  prints `machine: C64|C64 Ultimate (detected|rad.cfg MACHINE)`.
- LIST slowed with CTRL and HDN Shell's help still mirror only when the
  output ends, even with the row-0 progress rule. The user accepted this.
  The cause hasn't been traced on the bench.
- A power-off inside a snapshot hold (~3% of ticks) still hangs once.
- Neither the detection nor LOAD_PACK has run on an original C64 yet.
