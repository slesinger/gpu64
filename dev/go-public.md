# Going public

A plan for publishing gpu64. Written for the maintainer; delete or keep as
history once it is done.

## 1. How to say what it is

One sentence: **gpu64 is a graphics card for the Commodore 64.** The C64 runs
the program; the card draws.

The framing that survives contact with the community:

- The C64 is untouched. VIC-II, SID, CIAs, the 6510 at 1 MHz, 64 KB RAM, the
  KERNAL: all real, all in charge. Every game on gpu64 is a 6502 program on
  a real C64 doing its own input, logic, collision, AI and sound.
- gpu64 is a peripheral, in the same family as REU, SuperCPU, a Mouse, or
  an 80-column card on a C128. It is attached through the expansion port and
  a program has to ask it for anything.
- It does graphics work, and only on request: fill, blit, rotate, texture,
  depth-test, flip. It runs no game code, and it does not take over the
  machine. Take the cartridge out and the C64 is a C64.
- Its screen is a **second, independent output**, the way the C128's 80-column
  display is. It is not an overlay on the VIC-II picture.
- It is a new capability, not a claim about authenticity. Nobody is saying a
  Quake level on a C64 is "what the C64 does"; it is what a C64 plus a
  specific add-on can do, and the add-on is open hardware and open firmware.

### The objection: "that is not a true C64 any more"

Expect it, mostly from people who are right about the thing they are saying.
Do not argue it. Agree with the premise and move the point:

> Agreed: a C64 with a Pi doing the rasterising is not a stock C64, and
> nothing here claims otherwise. The demos are not "this is what a C64 can
> do." They are "this is what a C64 can do when you give it a graphics card,"
> in the same sense as a SuperCPU, a REU or a Mouse. Everything that matters
> in the program still runs on a 1 MHz 6510: the game loop, the controls, the
> sound, the logic. Without the cartridge it is an unmodified C64.

Points to have ready:

1. **Precedent.** REU, GeoRAM, SuperCPU, Final Cartridge, SIDKick, Ultimate
   carts: the scene accepts peripherals that do work the machine cannot. gpu64 is the same kind of thing.
2. **Honest numbers.** State what the 6502 does and what the Pi does, in the
   README and in every demo post. "The C64 sends 11 bytes of camera per
   frame" is a better answer than any argument.
3. **Compo rules are the scene's call.** gpu64 is not for "stock C64" compos
   and does not ask to be. Say so before somebody else does.
4. **It is a creative tool.** The goal is a graphics card for a C64: new
   things to make, not a replacement for old ones. Leave the 8-bit-purity
   crowd to enjoy their stock machines.

Do not: call it a "C64 port" of anything, claim a game "runs on the C64
alone", say "real C64 3D" without the qualifier, or imply the Pi is a
co-processor running the game.

Lead with the examples that make the split obvious: `rotate` (a 6502 that
never multiplies), `palette` (one command per frame) and `cube`, rather than
the Quake game, which invites the "it's just Quake on a Pi" reaction.

## 1b. Required before announcing: an easy way in

Decided 2026-12-08. The GitHub repository is already public (`v1.0.0`,
`slesinger/gpu64`), but the announcement waits for these two. Each has to work
end to end without hitting a problem. A newcomer's first hour decides whether
they stay. Each must **look simple and give a good picture quickly**.

### Step A: a starter repository

A separate, small repository that a beginner clones to start their own gpu64
game with Claude or another AI agent. This repository (`gpu64`) stays the full
SDK and reference. The starter repository is the front door.

What it must contain:

- **One small, complete example game**, playable and fun in a minute, short
  enough to read in one sitting. It must make the C64/Pi split obvious. It must
  not be Quake.
- **The SDK files it needs** (`gpu64.inc`, `gpu64_rt.inc`, `gpu64_pack.inc`
  as needed), vendored or pinned to a gpu64 release tag, so the starter
  repository builds on its own.
- **The PC simulator** (`runsim.py` / `prgsim` with `--ppm`), so the first
  result is a rendered HDMI frame **on the PC, before any hardware**. "I see
  my game" has to happen within minutes of cloning.
- **An `AGENTS.md` / `CLAUDE.md`** that routes any agent to a short, focused
  version of `docs/ai/AGENTS.md`: build, simulate, look at the PPM, deploy.
  It must not be the full API: link to `gpu64/docs/api/` for depth.
- **One command for each stage**: `make` (build), `make sim` (render frames
  to PNG), `make deploy` (SD card or C64U via `tools/deploy.sh --sd/--c64u`).
  It must have a dependency check that prints what is missing and how to
  install it (`64tass`, `python3`).
- **A README** for a person who has never written 6502: what you need, the
  three commands, then "open Claude Code and say: *make me a ... game*". It
  should have a picture of the example running.

**Blocker found 2026-12-08: the simulator does not run from a public
clone.** `tools/prgsim/gpu64class1.py` reads
`Source/Firmware/gpu64_3d_sintab.h`, and `tools/hostsim` (scenesim, which
renders class 1) and `tools/rastercheck` compile firmware sources. None of
these are in the public repository. Vendor the sine table into
`tools/prgsim`. For scenesim, either ship it prebuilt or publish the render
core it needs. Then test from a fresh clone.

Acceptance: a fresh clone on a clean Linux and macOS machine, an agent given
only "make me a simple shooter for gpu64", reaches a rendered frame on the PC
and a running program on a C64U without the user editing anything by hand.
Test this with someone who has not seen the project.

Open questions: which example game; C (Oscar64, see step B) or assembler as
the starter's language (C would share the binding with step B and is easier
for a beginner to read); Windows support (WSL only?).

### Step B: gpu64 in the HDN Shell coding agent

HDN Shell's coding agent (`../hdnsh`, `cloud/server-apps/coding_agent/`)
already writes Oscar64 C for the C64U. It has the Oscar64 includes and the
C64 AI docs in `cloud/oscar/`, and it injects and runs programs on the
machine. It should also vibe-code gpu64 games. From the HDN Shell prompt, a
user types:

> Udělej mi F1 racing hru s podporou gpu64

and gets a game running on the C64 screen + gpu64's HDMI output.

What has to exist:

- **A C binding for gpu64 for Oscar64.** Today the SDK is 64tass only. This
  means a header plus a small runtime (`gpu64.h` / `gpu64.c`): the compact
  port registers, the DATA stream, checked commands, the refresh ring,
  `SCENE_COMMIT`/flip, `LOAD_PACK`. Its behaviour must match `gpu64_rt.inc`
  exactly. It must pass the conformance suite (`tools/testprg.sh`
  equivalents) in C. Steps A and B can share this binding. It lives in this
  repository (`sdk/c/`) and is vendored into HDN Shell.
- **AI docs for the agent**, in the style of `cloud/oscar/docs/C_0x_*.md`: a
  `C_05_gpu64.md` covering the two-screen model, what the C64 does and what
  gpu64 does, the class 1 scene graph as the default path for 3D games, the
  error codes the agent will see, and two or three complete sample programs
  (`cloud/oscar/docs/samples/`). It is written from `docs/api/` and must not
  invent opcodes.
- **Asset pipeline in the agent's tools**: textures/meshes → `.reu` pack, so
  a racing game can have a track, cars and a sky without the user drawing
  anything. Upload the pack and use `LOAD_PACK`/`PACK_CACHE` on the C64U.
- **Feedback for the agent**: on the C64U it can already see the C64 screen.
  It also needs to see the HDMI picture, or at least gpu64's status. Options
  are the PC simulator's PPM before injecting, `GET_HEALTH`/`ERRCODE`
  readback on the machine, or a frame grab. Without it the agent works blind
  on the half of the game that matters.
- **Detection and a clear message** when no gpu64 is present, instead of a
  hung program.
- **A project template** in the agent's scaffold (`project_scaffold`) for a
  gpu64 game, so "with gpu64 support" selects it.

Acceptance: on a C64U with HDN Shell RR and gpu64 (C64U settings from
`docs/guide/c64u-gpu64.json`), the one-sentence prompt produces a playable
racing game on HDMI without the user touching code, files or settings.
Repeat with two or three other genres (shooter, maze, flight).

## 2. Before the first commit

### Strip (already done in the working tree)

- `They Stole a Million` disk image and everything derived from it: the
  `million/` folder is gitignored and not part of the release.
- `.sid` music files. The tune slot is optional; a silent stub is used when
  `gpu64_tune.bin` is absent.
- All built artefacts (`*.prg`, `*.reu`, `*.lst`) are gitignored.
- Quake game data (`games/quake/ID1/`) is gitignored; users supply it.

### Check by hand

- [ ] **`games/*/gpu64_hondani.bin`, `games/quake/hondani.art`.** `tools/hondani.py`
      says the logo is "the Doom port's ilogo6.art". If that art is not
      yours, it is third-party and needs the same treatment as the `.sid`s:
      remove or replace it before publishing.
- [ ] **Stunt Car Racer.** The game re-implements the original's track layouts
      from a public wiki image. It is a reimplementation with new code and
      meshes; keep the credits (it names the original), keep it clear that
      it is not affiliated, and consider whether to ship it at all under the
      original's name. Rename if in doubt.
- [ ] **Balloon sprite** (C64 User's Guide) in the stunts credits: say so in a
      third-party-assets note or replace it.
- [ ] No personal paths, device names, or credentials (`rg -n '/home/|/media/'`).
- [ ] Licence headers on every gpu64 file (see below).
- [ ] A photo or short video of the cartridge running. Nobody believes a text
      description of a second screen on a C64.

### Licence

- **gpu64 software: GPL-3.0-or-later**, Honza Slesinger. It already is, per
  file headers; the `LICENSE` file now states which licence covers what.
- **RAD** (software GPL-3, hardware CC BY-NC-SA 4.0) is referenced, not
  included. The repo is no longer a fork: the firmware (`Source/`), `Gerber/`
  and `Images/` are gitignored and stay on the maintainer's disk.
- Decide where the firmware lives (a second repo, or release binaries of
  `kernel_rad.img`). Until then the README says it is not part of this
  repository. If it is ever published, it contains RAD-derived files and
  must be GPL-3 with frntc's headers intact.

The header pass is done for everything under `sdk/ examples/ tests/ games/ tools/`.

### Fresh history

The working repository holds months of private history, bench logs and
notes. Publish a single clean commit and keep the old history private.

```
git checkout --orphan public-main
git add -A
git status                          # read it: no .prg/.reu, no million/, no ID1
git commit -m "gpu64 1.0"
git remote add origin git@github.com:<you>/gpu64.git
git push -u origin public-main:main
```

Keep the old repository as a private archive. Tag the first release `v1.0`
(the v1 API surface is frozen).

## 3. Relationship to RAD

The repository only references RAD; it contains none of its code or design.
Credit it in the README, link upstream for hardware, and tell its author
before announcing. If the firmware is published later and he wants the
additions upstreamed, that is a separate discussion with its own patch
series; the timing rules for the polling loop would be the first thing to
explain.

## 4. Where to announce

In rough order of audience fit: Lemon64 and Forum64 (hardware and
development); the RAD and Sidekick64 threads (where the hardware owners are);
CSDb for any release (with a demo, not a description); r/c64; the GitHub
repo's own README.

Post once, with a video, with the split stated in the first paragraph.
Answer the authenticity question calmly and once. Do not argue in
threads; the video does the arguing.

## 5. After going public

- Add a short `CONTRIBUTING.md`: bug reports welcome with a bench log; PRs for
  examples and docs are easy; firmware is out of scope for this repo.
- Issue templates: "bench report" (hardware, firmware build id, REU mode on?)
  catches the most common false report.
- Revisit this file after the first month and delete what the community
  already answered.
