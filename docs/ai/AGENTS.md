# gpu64 for AI coding agents

You are helping someone write a program for a **Commodore 64 with a gpu64
cartridge**. This page is everything you need to build it, check it, and get
it onto the hardware. Read it fully before writing code.

## The machine

- The program runs on the **C64**: a 1 MHz 6510 with 64 KB RAM. You write
  6502 assembly (64tass). There is no OS beyond the KERNAL.
- **gpu64** is a Raspberry Pi in the cartridge. It owns a separate HDMI
  screen (320x200 at 256 colours, or 80x50 text) and does graphics work on
  request. It never runs your game logic. Anything that needs a multiply,
  divide, projection or per-pixel loop belongs in a gpu64 command, not in
  6502 code.
- The C64's own VIC-II screen is unaffected and still available.
- The 6502 talks to gpu64 through seven registers at `$DFD8-$DFDE`: write
  a command's argument bytes in order to `DATA` (`ARG0` first; `PTR` skips
  to a later slot), then the opcode to `FIRE`. That write **halts the C64
  until the command finishes**; then read `ERRCODE`. A command missing any
  byte it reads is refused with `ARG_COUNT`, and `FIRE` empties the stream,
  so a retry must write its arguments again. Use the `#argb`/`#argw`/
  `#argblob` macros: they fail the build if bytes are written out of
  order.

## Repo map

| Path | Use |
|---|---|
| `sdk/gpu64.inc` | Register and opcode equates, staging macros. Include it. |
| `sdk/gpu64_rt.inc` | Small runtime: `dmInit`, `dmFlip`, `dmText`, `dmStop`, `dmHold`, ... Include it last. |
| `sdk/template/` | A working starter. Copy it. |
| `examples/` | Twelve programs, simple to advanced. Copy idioms from here. |
| `games/` | Large worked examples (class 1 scene graph, level data, sound). |
| `docs/guide/getting-started.md` | Register map, commands, blob descriptors. |
| `docs/guide/class2-recipes.md` | Class 2 limits at level scale: 8 lights, texture areas, multi-batch frames. |
| `docs/api/` | Reference by class: `class0-2d-reference.md`, `class1-3d-mesh-reference.md`, `class2-raster-reference.md`, `error-codes.md`. |
| `tools/examples.sh` | Assemble + simulate + render examples and games. |
| `tools/prgsim/runsim.py` | The simulator it uses. |

Look at the closest example before you write anything. If an opcode is not in
`sdk/gpu64.inc`, check the API reference rather than guessing a number.

## Writing code

```asm
	.include "gpu64.inc"
	#basicStub              ; RUN starts at $0810
start	jsr dmInit              ; always first: gpu64 state outlives programs
	...
	.include "gpu64_rt.inc"
```

- Stage arguments with `#argb off,val`, `#argw off,val`, `#argwv off,var`,
  `#argblob off,space,addr,len`, `#id16 val`. Fire with `#cmd OP_X` (class 0)
  or `#cmdc1 C1_X` (class 1).
- Draw into the hidden page, then `jsr dmFlip`. Do not draw to the visible
  page.
- Negative numbers in `.word` do not assemble in 64tass: use `.sint`.
- A loop variable called `a` in `.for` turns later `lsr a` into `lsr $03`.
  Use another name.
- RAD's macros do not parenthesise their arguments; avoid `?:`, `+`, `%` in
  macro arguments.

## The bus drops writes

About one register write in 35,000 to 180,000 never reaches gpu64, with no
error. A short program will not notice. A game that runs for minutes will.
Design for it:

1. A multi-write command can execute on a half-written argument block. For
   anything whose failure would be visible, use the checked-dispatch pattern
   in `games/quake/gpu64_demo_quake3d.a` (`csDispatch`): sequence number in
   `SEQ`, confirm with `SEQACK`.
2. Fence every readback with `SET_DMA_WINDOW` before trusting the bytes.
3. A retained 3D scene remembers every dropped write. Refresh node state on a
   rotation: [docs/api/state-refresh.md](../api/state-refresh.md).
4. Four destructive class 1 opcodes need `ARG15 = C1_KEY` in the same dispatch.
5. If one glitch appears once and cannot be explained, suspect this first.

## Verify before asking for hardware

Hardware time is the human's scarce resource. Everything below runs on a PC.

```
tools/examples.sh cube          # assemble + simulate + render one example
tools/examples.sh -v bounce     # also print the C64 screen
```

For your own program:

```
64tass -I sdk path/to/prog.a -o prog.prg          # never --nostart
python3 tools/prgsim/runsim.py prog.prg --demo --stop-after 400 --ppm=out/prog.ppm
```

Then **look at the PPM** (convert to PNG if your viewer needs it). A black
rectangle in the simulator is a black rectangle on the hardware. Run several
hundred frames: defects have started as late as frame 98. Class 1 programs are
rendered with `--c1-stream` and `tools/hostsim/scenesim`; see how
`tools/examples.sh` does it for `cube`.

Checklist before you say a program is done:

- [ ] Assembles without warnings.
- [ ] Runs 400+ frames in `runsim.py` in both display models (`tools/examples.sh` does both).
- [ ] You looked at the rendered frame and it is what was asked.
- [ ] It ends cleanly on RUN/STOP (`dmStop` / `dmHold`).
- [ ] If it uses class 1 over time: state refresh is in place.

## Deploying to the SD card

The human takes the SD card out of the Pi in the cartridge, mounts it on
their PC, and tells you the mount point. Never guess it, never write to a
device you were not told about.

| What | Where on the card |
|---|---|
| A program | `<mount>/RAD_PRG/yourname.prg` |
| Its data file (loaded by `gpuLoadPack`) | next to it, same name: `<mount>/RAD_PRG/yourname.reu` |

For one program, `cp prog.prg <mount>/RAD_PRG/` is the deployment. Do not
name your own programs `gpu64*` and do not put them in `RAD_PRG/gpu64/`:
that folder belongs to this repo's programs and `tools/deploy.sh --sd <mount>`
replaces it, and prunes stray `gpu64*.prg` from `RAD_PRG/`.

On a C64 Ultimate a loose `.prg` cannot be used: its *Run* switches the
cartridge port off. Put the program on a `.d64`
(`c1541 -format "mine,01" d64 mine.d64 -write prog.prg MINE`) and have the
human **Mount** it and type `LOAD"*",8,1` and `RUN`. If the C64U is on the
network, `tools/deploy.sh --c64u <address>` puts this repo's programs on it
the same way.

This repo's programs always use one layout, from `tools/layout.sh`:
`gpu64/1-games/`, `gpu64/2-examples/`, `gpu64/3-tests/` (`.prg` on the RAD
card under `RAD_PRG/`, one `.d64` per program on a C64U).

Then tell the human exactly what to do at the machine:

1. Put the card back, power on. gpu64 starts by itself and detects whether
   it is in an original C64 or a C64 Ultimate; there is no mode to select.
2. Load and run the program (original C64: the cartridge button opens the
   RAD menu, which lists `RAD_PRG/`; C64 Ultimate: Mount the `.d64`, then
   `LOAD"*",8,1` and `RUN`).
3. Report what the HDMI screen and the C64 screen show.

A program with a data file loads it itself with `LOAD_PACK`
(`sdk/gpu64_pack.inc`); on an original C64 never tell the human to select
an image. On a C64 Ultimate, the first time (or after the data file
changed), the human loads the `.reu` into the C64U's REU in its file
browser before step 2; the game copies it onto gpu64's card. A data file
needs a stamp for that: `tools/pack_levels.py --stamp FILE` as the last
build step (packs built by pack_levels.py have one).

The card boots `kernel_rad.img`; its firmware is not built from this repo.

## Reading a failed run

- HDMI shows a plain copy of the C64's text screen: no command ever
  succeeded. The cartridge is in mirror mode. Check REU mode and the SD card.
- HDMI frozen, C64 alive: look at `ERRCODE`/`STATUS`
  ([error-codes.md](../api/error-codes.md)).
- A glitch once in tens of thousands of commands: the bus floor above, not
  your code.

## Hard limits

- The Pi firmware is not part of this repo. If the hardware behaves
  differently from the documentation, report it; do not work around it silently.
- The v1 API is frozen; do not invent opcodes.
- 3D coordinates are 8.8 fixed point; the far plane cannot exceed 127.99
  units. Axes: +x right, +y up, +z away.
- Do not add third-party copyrighted assets (music, game data) to the repo.
