# C64U bench plan, December 2026

C64 Ultimate only; the original C64 stays in the cupboard. A checklist to
take to the bench. Write the result next to each item (OK / FAIL + what the
screens showed), and take photos of anything odd.

## 0. Before the bench (PC)

- [x] `tools/testprg.sh`: all 13 conformance tests ok (2026-12-08).
- [x] `tools/examples.sh`: all 12 examples and 6 games ok (2026-12-08).
- [x] gpu64 SD card (2026-12-08): firmware `src:d8bc78b7` flashed (the
      previous one kept as `kernel_rad.img_prev_20261129e_f2e9f0e3`), and
      `tools/deploy.sh --sd` put 28 programs in `RAD_PRG/gpu64/`.
      `SD:CACHE` holds the current `QUAKE.REU`. `STUNTS.REU/.KEY` were moved
      to `CACHE_bak_20261208/` so that step 4 is a real first copy.
- [ ] `tools/deploy.sh --c64u <ip>`: puts `gpu64/1-games`, `2-examples`
      (now with `12-budget`), `3-tests` on the C64U, with files read back
      and compared. The first upload of `quake.reu` (14 MB) takes minutes.
- [ ] C64U settings as in `docs/guide/c64u-gpu64.json`: Cartridge Preference
      Manual, I/O2 Both, REU Enabled 16 MB, **Ultimate Audio Disabled**.
- [ ] HDN Shell RR on for the whole session: the same cartridge that passed
      on 2026-11-29 (`hdnsh/release/hdn-rr38p-tmp12reu.crt`). HDN Shell has
      not changed since, so it needs no reflash.

How to load anything on the C64U: Mount the `.d64`, `LOAD"*",8,1`, `RUN`.
Never use the browser's *Run*: it switches the cartridge port off.

## 1. Which firmware is on the card (2 min)

- [ ] Power on and read the boot log on HDMI: `Run: bc0 build ...` should
      say **`src:d8bc78b7`**, the last build. The sources on the PC were
      restored to exactly this digest on 2026-12-08. If the card has
      something else, stop and tell me before testing further.
- [ ] The log shows `machine: C64 Ultimate (detected)`.

## 2. Conformance suite (10 min)

Repeats the 2026-11-28 run on the same firmware: a baseline, so a later
failure means something changed.

- [ ] `3-tests`: system, draw, blit, math, float, pages, polys, raster,
      reset, sectors, things, walls, world. Each ends with VERDICT
      PASS/FAIL on the C64 screen.

## 3. The new example: 12-budget (5 min)

Never run on hardware. What to expect:

- HDMI: a dark green tiled floor with 16 orange lamps on a grid. Round
  pools of light around **some** of them: only the 8 nearest the spot the
  camera looks at are lit. A floating lamp marker in the middle. The camera
  glides along and back.
- Every ~4 s (256 frames) the area changes: grey floor with yellow lamps
  ↔ green floor with red lamps.
- C64 screen: `PAGES 003`, `TEX 002`, `FREE KB $1FFE` (or near), `LAMPS
  ACC 016 REJ 000`, `MARKER ACC 001 REJ 000`, the eight lamp numbers
  changing as it moves, `ERRORS 0000`.
- [ ] Let it run 5 minutes. Note ERRORS and LAST. A few errors in 5
      minutes is the bus floor; a steady count is a defect.
- [ ] RUN/STOP returns to READY.

## 4. Game data on the C64U: the open pack-cache questions (20 min)

From `dev/c64u_pack_cache_design.md` "Open (bench)":

Quake's pack is already cached on the card, so Quake starts without this
step. Stunts' cache was moved aside, so Stunts tests the copy:

- [ ] In the C64U file browser, load `stunts.reu` into the REU. Does the
      cartridge port stay on (HDMI keeps the mirror/holding screen)?
- [ ] Then Mount the stunts `.d64`, `LOAD"*",8,1`, `RUN`. Did the REU
      contents survive the mount and LOAD/RUN? (The game finds its stamp and
      copies the pack; if not, it reports that the pack is missing.)
- [ ] **Time the copy** (stopwatch, from RUN to the title screen). It is
      0.95 MB; multiply by 14.8 for Quake's 14 MB. The model says about a
      minute for Quake.
- [ ] Second start, without loading the REU again: the game should skip
      the copy (SD:CACHE hit) and be at the title in seconds.
- If the copy fails, Stunts can still be tested by moving the files in
  `CACHE_bak_20261208/` back to `CACHE/` (card in the PC).

## 5. Games: a short play each (25 min)

- [ ] **Quake**: start E1M1, walk to the first door, shoot something, pause
      (←), quit to the main menu. Note any black flash or freeze.
- [ ] **Stunt Car Racer** (latest tuning was never run on hardware):
  - [ ] Crests on the straights throw a fast car into the air, and a hard
        landing knocks it out of line.
  - [ ] Brakes are weaker; braking in a bend makes the car run wide.
  - [ ] Tyre squeal while braking hard, a crunch on car-to-car contact.
  - [ ] Three balloons in the sky, drifting.
  - Report the feel: too jumpy / not enough, brakes too weak / OK.
- [ ] **NIGHTHAWK**: autopilot take-off (F3), cockpit view (F1).

## 6. Coexistence with HDN Shell RR (10 min)

Needed for step B of `go-public.md` §1b (the HDN Shell agent writing gpu64
games).

- [ ] HDN Shell RR active, gpu64 in the port: HDMI mirrors the C64 screen,
      the HDN Shell prompt and help.
- [ ] From HDN Shell, start a gpu64 example (say `05-bounce`) the way its
      coding agent would inject a program (if that already works
      for an arbitrary PRG). Does gpu64 draw? Does it return to the shell?
- [ ] Known and accepted: slowed LIST and HDN help mirror only when the
      output ends.

## 7. Power cycling (10 min, optional)

- [ ] Power the C64U off and on 10× under a running mirror, at different
      moments. Count the hangs (black HDMI that needs a gpu64 reset). The
      known residue is about 3% of ticks, so 0-1 hangs in 10 is expected;
      more than that is news.

## 8. Long run (unattended, 30+ min)

- [ ] Leave `12-budget` or the Quake title/demo running for half an hour.
      At the end: still animating? ERRORS on the budget screen?

## Afterwards

Bring back: the boot log build id, a photo of each C64 screen with numbers
(budget, any FAIL), the copy times, and notes on the Stunt feel. Results go
into `dev/progress_tracker.md` and the open items in the design notes get
closed or updated.
