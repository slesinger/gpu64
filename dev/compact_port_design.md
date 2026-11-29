# The compact port: seven registers at $DFD8

Built 2026-11-17 on branch `compact-port`. It replaces the 25-register block
at $DF50–$DF68, and supersedes the address choice in
[uci_register_remap_design.md](uci_register_remap_design.md). The opcodes and
their argument layouts did not change. Only the I/O interface changed.

## Why it moved

On a C64 Ultimate the user wants these all enabled at once: the internal REU
(16 MB), the Command Interface (UCI), Ultimate Audio, the HDN Shell virtual
cartridge, and the DMA, FTP and web-remote services. With them on, IO2
looks like this:

| Range | Owner |
|---|---|
| $DF00–$DF0A (decoded to $DF1F) | REU — gpu64 serves it, the Ultimate's own REU is off |
| $DF1C–$DF1F | UCI |
| $DF20–$DFFF | Ultimate Audio: seven 32-byte channel blocks from $DF20 |

The old block at $DF50 sits inside audio channels 1–2, so either Ultimate
Audio had to be off or gpu64 could not run. The audio channel blocks do not
decode every offset. In channel 5 (base $DFC0), offsets $18–$1E are written
by nothing, and that is where the port now sits. Seven registers is what
fits.

## Hard constraint: no slower than before

The bus has cost months already (see the progress tracker). The port must
not add work to the polling loop, and must not add C64 writes per command:

- **Per command, the write count is unchanged.** It is one `DATA` write per
  argument byte, which was one `ARGn` write per byte before, and one `FIRE`.
  A `PTR` write is needed only for a gap. In practice that means the
  destructive `$A5` key in ARG15 (+1 write) and `DRAW_WORLD`'s key in ARG9
  (+1). The check pair does **not** need one: see "The trailing check
  pair" below. A first version did need it, and nighthawk's class-1 traffic
  measured +14806 writes in 1500 frames (+7%), one per checked command.
  Measured with the trailing pair, against HEAD over the same 1500 frames:
  nighthawk 200846 vs 200850 writes, stunt 182707 vs 182703, the Quake
  game 142760 vs 142757. The remaining few are the `$A5`-keyed commands.
- **Per access, the polling loop does the same work.** The in-port test is
  one subtract and one compare (`GPU64_IN_PORT`). A DATA write is a store
  at `sArg[ptr]`, a mask OR and a pointer increment, all in registers. The
  REU decode path is untouched, per the REU write-pressure rule.
- **The dispatch gets one AND and compare** against the opcode's need
  mask, while the bus is already held. It also clears 32 bytes after
  every command.

## The register map

| Addr | Write | Read |
|---|---|---|
| $DFD8 | `CLASS` (sticky) | `STATUS` |
| $DFD9 | `DATA`: `arg[ptr] = d; mask \|= 1<<ptr; ptr = (ptr+1) & 31` | `RESULT` |
| $DFDA | `SEQ` | `SEQACK` |
| $DFDB | `FIRE` (opcode, dispatches) | `ERRCODE` |
| $DFDC | `PTR` (`ptr = d & 31`) | `COUNT` (ptr) |
| $DFDD | `ID_LO` (sticky) | `ID_LO` |
| $DFDE | `ID_HI` (sticky) | `ID_HI` |

**Why the high nibble is $D.** The address multiplexer repair
(`GPU64_MUX_BAD_NIBBLES`) relies on a half-switched '257 only ever *adding*
A6/A7 one-bits to the sampled high nibble. $D already has both bits set, so
no access to the port can be mis-sampled *out* of it. Only $1x, $5x and $9x
can be mis-sampled *into* it, and IO2 has nothing gpu64 cares about at those
addresses. REU's $0x can only become $4x, $8x or $Cx, so it never lands in
the port. The valid-nibble mask is now {$0, $D}, or {$0, $6, $D} for a
`GPU64_SNIFF_ENABLED` build, which keeps its pattern registers at
$DF6A–$DF6F.

## The argument stream

Before, argument bytes had an address each and were never cleared. A
dropped `ARGn` write went undetected, and the command executed on the
previous command's byte. Now:

1. **`FIRE` captures and resets.** It takes the mask and pointer, sets both
   to 0, dispatches, and then zeroes all 32 slots. No byte of one command
   reaches the next. That holds even for opcodes that read a slot their
   stream did not write, such as `DRAW_WORLD`'s key or `MAT_SCALE`'s float
   tail; they read 0.
2. **Every opcode's length is checked, every time.** The need mask comes
   from the per-opcode byte counts in the reference tables
   (`gpu64_apiArgMask()`). If `(mask & need) != need`, the command is
   refused with `ERR_ARG_COUNT` ($0D), `RESULT` = the pointer, and nothing
   executes. A lost `DATA` write leaves the last needed slot empty, so it
   is caught. The check runs before the key and check-byte gates, so a
   short stream is reported as what it is.
3. **There are 32 slots, not 16.** An overrunning stream lands in slots
   nothing reads instead of wrapping onto ARG0.
4. **PTR handles gaps.** A slot skipped with `PTR` reads 0 and is not in the
   mask, so an opcode that needs it is refused.

The one-shot key (ARG15) and check byte (ARG14) work as before. The `$A5`
key is written after `PTR` = 15. The check pair normally trails the
arguments; see below.

### The trailing check pair

At `FIRE`, before the key is read (`trailingCheck()` in gpu64_api.cpp,
`trailing_check()` in the model). The bus is already held, so the polling
loop does no extra work. Let `k` be the last stream byte, `n = k & 15`, and
`L` = the opcode's highest needed slot + 1.

- `k` = `$D0|n`, `n ≤ 13`, `ptr == n+2` and `ptr != L`: move the last two
  bytes to ARG14/ARG15 and drop them from the mask.
- `ptr == L+1` and `k` = `$D0|L`: a checked stream that lost a byte. Refuse
  it with `ARG_COUNT`.

`n` comes from the key, not from the opcode. The first version used the
opcode's length, and a bit flip in `FIRE` then turned a checked command into
an unchecked one: the pair was not recognised, so the opcode the flip
produced ran unchecked, or answered `BAD_OPCODE`, which `stage2` does not
retry. The Quake game's `RING ERR` went 0 → 14 under `--bus-fault=data:300`.
Keyed on the key, the flipped opcode is in the XOR and is refused with
`BAD_ARGS` as before. `RING ERR` is back to 0.

`ptr != L` is the false-positive guard. An unchecked command sends exactly
`L` bytes, and its last byte may well equal `$D0|(L-2)`, for example a
negative coordinate's high byte. That stream is never touched. The residue:

- An unchecked stream *longer* than its opcode, whose last byte happens to
  be `$D0|(ptr-2)`, is relocated and then fails the check (`BAD_ARGS`). No
  program in the tree sends overlong streams.
- A checked command whose `FIRE` flips into an opcode with `L = n+2` runs
  that opcode unchecked, on the pair as its last two bytes. Strict mode
  refuses it unless the opcode is strict-exempt.

### What it still does not catch

- A dropped `ID_LO`/`ID_HI` write. They are sticky by design, so a run of
  commands on one id writes them once.
- A bit flipped in a byte that did arrive. The check byte covers that.
- A dropped `PTR` write followed by exactly enough `DATA` writes to fill
  the need mask. In practice that only happens for key-only commands, where
  the key then lands in ARG0. The key is then missing, so the command is
  refused anyway.
- A phantom `FIRE` in the middle of a program's staging. It finds a
  partial stream; if that covers the need mask it executes. Strict mode
  and the key still apply.

## Decisions made with the user (2026-11-17)

- **Strict stream:** FIRE resets the pointer, the length is checked on every
  command, and PTR handles gaps.
- **One layout everywhere** at $DFD8. $DF50 is retired; there is no
  compatibility window.
- **SEQ kept.** It is the only detector for a lost `FIRE` write. A reply
  mailbox (Pi-written result block) was discussed and deferred.
- **ID kept** as sticky, readable registers.
- **Slots cleared after every dispatch.**
- **`DRAW_WORLD`'s key in ARG9 is required.** Its need mask is $020F
  (ARG0–3 and ARG9). It was optional before, which under a strict stream
  would have meant "ARG9 might be a stale byte".

## C64-side consequences

Things that changed in programs, found while converting every program in
the tree:

- **A retry must restage.** `FIRE` empties the stream, so re-firing alone
  sends nothing and is refused with `ARG_COUNT`. Every retry loop now
  re-writes its arguments: stage2 in the games, and `scPosSend`/`scRotSend`
  in quake3d.
- **Descending staging loops became ascending ones.** `sta ARG,x` with
  `dex` filled the block back to front, but a stream must start at ARG0.
- **The games' `stage2` and their SCENE_COMMIT** write the check and key
  straight after the arguments, with no `#argat 14`.
- **Key-only class 1 commands** (`LOOP_STOP`, `SCENE_RESET`, …) need
  `#argat 15` first. That is one extra write. The Quake game, which is full
  to $A000, shares it as a `keyDestr` subroutine.
- **ERRCODE range filters.** The games treated any ERRCODE ≥ $0D as an
  unreadable bus value and reported OK. They now use `cmp #$0e`, because
  otherwise `ARG_COUNT` would have been swallowed. The checked-command
  retry (stage2) now retries on `ARG_COUNT` as well as `BAD_ARGS`.
- **Argument bytes were never readable.** quake3d's `sfMove` read `ARG`
  back for the flash position, got $FF, and the refresh ring re-sent that.
  It now keeps its own copy (`posStaged`). This was a pre-existing bug the
  conversion exposed.
- **`SET_COLORMAP` with levels = 0** must still send all 7 bytes. The old
  test sent only `ARG6`.
- **The RMW probe** (`tests/gpu64_probe_rmw.a`) moved its indexed-store
  offsets so the dummy read lands on DATA ($DFD9) and the real access lands
  outside IO2. `inc FIRE` is exercised under an invalid CLASS, so it
  answers `BAD_CLASS` and executes nothing.

### The assembly-time order check

`sdk/gpu64.inc` (and `tests/gpu64_port.inc` for the bench tests) tracks
where the stream is at assembly time in `gpuAP`. Every staging macro
(`#argb`, `#argw`, `#argblob`, `#argcd`, `#stad`/`#stxd`/`#styd`) fails the
build if its slot is not the next one. Two macros move the check:

- `#argat n` emits `lda #n / sta PTR`, so it clobbers A.
- `#argsync n` emits nothing. Use it at a label that is reached with a
  stream already begun, or after a `jsr` that stages bytes.

`#cmd*`, `#kcmd*` and `#fireop` reset it to 0. The FIRE macro is called
`fireop` because 64tass symbols are case-insensitive and `FIRE` is the
register.

## Not converted

- `million/`: it is git-ignored, and its build was already broken.
- `tests/gpu64_trigger_pattern.a`: a milestone-2 relic that writes $DF50
  on purpose.

## Verification

- Every program under `tests/`, `examples/` and `games/` assembles.
- The firmware builds.
- `tools/testprg.sh` and `tools/examples.sh` run with dispatch traces on
  the converted tree. The traces are compared against HEAD over each
  opcode's need slots plus 14/15.
- The three games, 1500 frames each, against HEAD: the same frame and
  dispatch counts, and the same final game state on the C64 screen.
  Class-1 streams are identical on need slots plus ARG14/15, apart from
  shifted C64 blob addresses and the stale bytes HEAD left behind.
- The Quake game under `--bus-fault=…:300` from frame 30, commands believed
  wrong (the dispatch judge):

  | Fault | HEAD | Compact port |
  |---|---|---|
  | drop | 15 | **1** (246 caught as `ARG_COUNT`) |
  | data (bit flip) | 15 | 17 (all on the unchecked `$15`) |

- **Bench: not yet run.**
