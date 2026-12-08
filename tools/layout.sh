#!/usr/bin/env bash
# Copyright (c) 2026 Honza Slesinger. GPL-3.0-or-later (see LICENSE).
#
# layout.sh - build the user-facing gpu64/ folder from the built programs.
#
# This is the ONE place that decides what a user gets and under which name.
# tools/deploy.sh (bench) and tools/release.sh (GitHub release) both call it,
# so the RAD card, the C64 Ultimate and a release always look the same:
#
#   gpu64/README.txt
#   gpu64/1-games/     quake  stunts  nighthawk, and next to each game
#                      its data file (quake.reu, stunts.reu)
#   gpu64/2-examples/  01-hello ... 12-budget   (simplest first)
#   gpu64/3-tests/     test-system ... test-world (conformance suite)
#   gpu64/4-dev/       hardware probes, only with --with-dev
#
# Two flavours, same names, different file type:
#   prg  for the RAD card (SD:RAD_PRG/gpu64/): the RAD menu starts a .prg
#        directly. Original C64.
#   d64  for a C64 Ultimate (<SD or USB>/gpu64/), and for any disk drive
#        emulator: one program per .d64, so LOAD"*",8,1 always loads it. The
#        C64U's own Run and Mount & Run switch the cartridge port off; only
#        Mount followed by a typed LOAD keeps gpu64 connected.
#
# A game's data file sits next to it under the same name, in both flavours:
# quake.prg + quake.reu on the RAD card, quake.d64 + quake.reu on a C64U.
# gpu64 reads it from there itself on the RAD card; on a C64U the player loads
# the .reu into the C64U's REU once, and the game copies it from there onto
# gpu64's card (sdk/gpu64_pack.inc).
#
# Usage:
#   tools/layout.sh <outdir> prg|d64 [--with-dev] [--prg-dir DIR] [--data FILE]...
#
# --prg-dir: where the built .prg files are, flat, named as the tree names
# them (gpu64_demo_game.prg ...). Default: the tree itself (examples/, tests/,
# games/*/). The result is <outdir>/gpu64/, replaced if it exists.
#
# --data: a game's data file, put in 1-games/ next to the game its name
# names (quake.reu -> quake). Repeatable. Without any, the tree's own:
# games/stunts/stunts.reu and build/quake.reu, each if it is built.
set -euo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT="${1:-}"; FLAVOUR="${2:-}"; shift 2 || true
WITHDEV=0; PRGDIR=""; DATA=(); DATASET=0
while [ $# -gt 0 ]; do
	case "$1" in
	--with-dev) WITHDEV=1; shift;;
	--prg-dir) PRGDIR="$2"; shift 2;;
	--data) DATA+=("$2"); DATASET=1; shift 2;;
	*) echo "unknown option $1" >&2; exit 2;;
	esac
done
[ -n "$OUT" ] && { [ "$FLAVOUR" = prg ] || [ "$FLAVOUR" = d64 ]; } \
	|| { echo "usage: tools/layout.sh <outdir> prg|d64 [--with-dev] [--prg-dir DIR] [--data FILE]..." >&2; exit 2; }
[ "$FLAVOUR" = d64 ] && ! command -v c1541 >/dev/null && { echo "error: c1541 (VICE) not found" >&2; exit 1; }

# find_prg <tree name> : path of the built program
find_prg() {
	local n="$1" f
	if [ -n "$PRGDIR" ]; then f="$PRGDIR/$n.prg"
	else f=$(ls "$REPO"/examples/$n.prg "$REPO"/tests/$n.prg "$REPO"/games/*/$n.prg 2>/dev/null | head -1 || true)
	fi
	[ -n "$f" ] && [ -f "$f" ] || { echo "error: $n.prg not built (tools/examples.sh, tools/testprg.sh)" >&2; exit 1; }
	echo "$f"
}

G="$OUT/gpu64"
rm -rf "$G"; mkdir -p "$G"

# put <folder> <user name> <tree name>
put() {
	local dir="$1" name="$2" src; src=$(find_prg "$3")
	mkdir -p "$G/$dir"
	if [ "$FLAVOUR" = prg ]; then
		cp "$src" "$G/$dir/$name.prg"
	else
		local up; up=$(echo "${name#[0-9][0-9]-}" | tr 'a-z' 'A-Z' | cut -c1-16)
		c1541 -format "gpu64 ${up:0:10},g6" d64 "$G/$dir/$name.d64" \
			-write "$src" "$up" >/dev/null 2>&1 || { echo "error: c1541 failed on $name" >&2; exit 1; }
	fi
}

put 1-games quake     gpu64_demo_game
put 1-games stunts    gpu64_demo_stunt
put 1-games nighthawk gpu64_demo_nighthawk

i=1
for n in hello text80 palette sprites bounce rotate matrix cube raycast walls sectors budget; do
	put 2-examples "$(printf %02d $i)-$n" "gpu64_demo_$n"; i=$((i+1))
done

for n in system draw blit math float pages polys raster reset sectors things walls world; do
	put 3-tests "test-$n" "gpu64_test_$n"
done

# The data files, next to their games. FAT does not care about case; the
# lower-case name sorts next to the game in every file browser.
if [ $DATASET = 0 ]; then
	for f in "$REPO/games/stunts/stunts.reu" "$REPO/build/quake.reu"; do
		if [ -f "$f" ]; then DATA+=("$f"); else echo "    note: $(basename "$f") not built -- not in this layout"; fi
	done
fi
for f in "${DATA[@]}"; do
	b=$(basename "$f" | tr 'A-Z' 'a-z')
	[ -f "$G/1-games/${b%.*}.$FLAVOUR" ] || { echo "error: $b names no game in 1-games/" >&2; exit 1; }
	cp "$f" "$G/1-games/$b"
done

if [ $WITHDEV = 1 ]; then
	for f in "$REPO"/tests/gpu64_probe_*.prg; do
		[ -e "$f" ] || continue
		b=$(basename "$f" .prg); put 4-dev "${b#gpu64_}" "$b"
	done
fi

if [ "$FLAVOUR" = prg ]; then
	cat > "$G/README.txt" <<'TXT'
gpu64 programs for the RAD cartridge (original C64)
===================================================

Press the cartridge button for the RAD menu, open gpu64/ and pick a program.

FOLDERS
  1-games     quake      Quake, episode 1      (data: quake.reu)
              stunts     Stunts, a stunt-track racer (data: stunts.reu)
              nighthawk  A night flight game
  2-examples  01 ... 11  Short demos, simplest first
  3-tests     test-*     Conformance suite; each ends with VERDICT PASS/FAIL.
                         Start with test-system.

GAME DATA
  A game's .reu sits next to its .prg, under the same name, and the game
  loads it by itself. You never select it (the menu does not even list it).
  A new game: copy its .prg and .reu into the same folder.
TXT
else
	cat > "$G/README.txt" <<'TXT'
gpu64 programs for the C64 Ultimate (and disk drive emulators)
==============================================================

Each .d64 holds exactly one program.

HOW TO START ONE
  1. Select the .d64 in the file browser and choose MOUNT
     (not "Run", not "Mount & Run": those switch gpu64 off).
  2. Leave the menu and type:
        LOAD"*",8,1
        RUN
     A game takes about a minute to load at disk speed.

If gpu64 seems dead (HDMI shows only a copy of the C64 screen), something
was started with Run. Power-cycle the C64U, then start again as above.

FOLDERS
  1-games     quake.d64      Quake, episode 1      (data: quake.reu)
              stunts.d64     Stunts, a stunt-track racer (data: stunts.reu)
              nighthawk.d64  A night flight game
  2-examples  01 ... 11      Short demos, simplest first
  3-tests     test-*.d64     Conformance suite; each ends with VERDICT PASS/FAIL.
                             Start with test-system. On a C64U, test-blit and
                             test-math fail one check ("REU EXACT"): expected,
                             gpu64 cannot see the C64U's own REU.

GAME DATA
  A game's .reu sits next to its .d64, under the same name. Keep them
  together: a new game is a .d64 and a .reu, copied into the same folder.
  The first time you play a game, load its .reu into the C64U's REU: in the
  file browser, RETURN on the .reu, then "Load in to REU". Then MOUNT the
  .d64 and LOAD"*",8,1 and RUN. The game copies the data onto the gpu64
  cartridge (quake: about a minute); after that it
  starts at once without loading the .reu. For a new version of a game,
  load its new .reu into the REU once. This needs, in the C64U's settings:
  REU on, 16 MB (see c64u-gpu64.json on the gpu64 card).
TXT
fi

echo "==> $G ($FLAVOUR): $(find "$G" -type f -name "*.$FLAVOUR" | wc -l) programs"
