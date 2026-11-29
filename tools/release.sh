#!/usr/bin/env bash
# Copyright (c) 2026 Honza Slesinger. GPL-3.0-or-later (see LICENSE).
#
# release.sh - build everything a GitHub release contains.
#
#   tools/release.sh v1.0 --kernel /path/to/kernel_rad.img
#
# Output, in out/release/<version>/ (upload these to the release):
#
#   kernel_rad.img                    the firmware (as given with --kernel)
#   gpu64-<ver>-sdcard.zip            unzip onto the gpu64 (RAD) SD card: the
#                                     firmware and RAD_PRG/gpu64/ (the programs
#                                     as .prg, each game's .reu next to it)
#   gpu64-<ver>-disks.zip             unzip onto a C64 Ultimate's SD or USB
#                                     stick: gpu64/ with one program per .d64,
#                                     each game's .reu next to it
#   SHA256SUMS
#
# Both zips hold the same gpu64/ folder (tools/layout.sh decides it): games,
# examples, conformance tests, and each game's data file next to the game.
# On a C64U the player loads the .reu into the C64U's REU before the first
# start, and the game copies it from there onto the gpu64 card.
#
# Options:
#   --kernel FILE      firmware image to ship. Without it, if the firmware
#                      tree is present, it is built with tools/build.sh.
#   --sd-base DIR      a RAD SD card base (bootloader, config.txt, ...) to merge
#                      under the overlay, giving a complete card. Optional.
#   --with-quake-data  include build/quake.reu. It is converted from Quake's
#                      game data: only do this if you are sure you may
#                      redistribute it. OFF by default.
#
# Release builds are reproducible from the repo alone: games are assembled in
# a scratch copy so a developer's own title tunes (games/*/gpu64_tune.bin)
# can never leak into a release; a silent stub is used instead.
set -euo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
VERSION=""; KERNEL=""; SDBASE=""; WITHQUAKE=0
while [ $# -gt 0 ]; do
	case "$1" in
	--kernel) KERNEL="$2"; shift 2;;
	--sd-base) SDBASE="$2"; shift 2;;
	--with-quake-data) WITHQUAKE=1; shift;;
	-h|--help) sed -n 2,34p "$0"; exit 0;;
	-*) echo "unknown option $1" >&2; exit 2;;
	*) VERSION="$1"; shift;;
	esac
done
[ -n "$VERSION" ] || { echo "usage: tools/release.sh <version> [--kernel FILE] [--sd-base DIR] [--with-quake-data]" >&2; exit 2; }
PY="${PYTHON:-python3}"
for t in 64tass c1541 zip rsync "$PY"; do
	command -v "$t" >/dev/null || { echo "error: $t not found" >&2; exit 1; }
done

"$PY" -c "import numpy" 2>/dev/null || { echo "error: $PY needs numpy (stunts generator). Try: python3 -m venv out/venv && out/venv/bin/pip install numpy && PYTHON=out/venv/bin/python tools/release.sh ..." >&2; exit 1; }

OUT="$REPO/out/release/$VERSION"
WORK="$REPO/out/release-work"
rm -rf "$OUT" "$WORK"
mkdir -p "$OUT" "$WORK/prg" "$WORK/src" "$WORK/sd/RAD_PRG"

# ---- firmware ---------------------------------------------------------
if [ -z "$KERNEL" ]; then
	if [ -x "$REPO/tools/build.sh" ] && [ -d "$REPO/Source/Firmware" ]; then
		echo "==> building firmware"
		"$REPO/tools/build.sh"
		KERNEL="$REPO/external/Circle/app/Firmware/kernel8.img"
	else
		echo "error: no firmware. Pass --kernel /path/to/kernel_rad.img" >&2; exit 1
	fi
fi
[ -f "$KERNEL" ] || { echo "error: $KERNEL not found" >&2; exit 1; }
cp "$KERNEL" "$OUT/kernel_rad.img"

# ---- assemble ---------------------------------------------------------
# asm <srcdir> <src> <name> : assemble src into $WORK/prg/<name>.prg
asm() {
	local dir="$1" src="$2" name="$3"
	( cd "$dir" && 64tass --cbm-prg -I "$REPO/sdk" -o "$WORK/prg/$name.prg" "$src" >"$WORK/asm.log" 2>&1 ) \
		|| { echo "ASSEMBLE FAIL $name"; tail -15 "$WORK/asm.log"; exit 1; }
}

echo "==> assembling"
# Examples and tests live in files that only include the SDK.
for f in "$REPO"/examples/gpu64_demo_*.a; do
	b=$(basename "$f" .a); asm "$REPO/examples" "$f" "$b"
done
for f in "$REPO"/tests/gpu64_test_*.a; do
	b=$(basename "$f" .a); asm "$REPO/tests" "$f" "$b"
done
# Games, in a scratch copy: no developer tune, no generated leftovers.
for g in nighthawk quake stunts; do
	mkdir -p "$WORK/src/$g"
	rsync -a --exclude '*.prg' --exclude '*.reu' --exclude 'ID1' --exclude 'gpu64_tune.bin' \
		"$REPO/games/$g/" "$WORK/src/$g/"
	cp "$REPO/sdk/tune_silent.bin" "$WORK/src/$g/gpu64_tune.bin"
done
GPU64_ROOT="$REPO" "$PY" "$WORK/src/stunts/gen_stunt.py" >/dev/null
for f in "$WORK"/src/*/gpu64_demo_*.a; do
	b=$(basename "$f" .a); asm "$(dirname "$f")" "$f" "$b"
done
DATA=(--data "$WORK/src/stunts/stunts.reu")
if [ "$WITHQUAKE" = 1 ]; then
	[ -f "$REPO/build/quake.reu" ] || { echo "error: build/quake.reu missing (tools/gen_quakelevel.py + pack_levels.py)" >&2; exit 1; }
	DATA+=(--data "$REPO/build/quake.reu")
else
	echo "note: quake.reu NOT included (pass --with-quake-data to include it)"
fi

# ---- the gpu64/ folder, both flavours -----------------------------------
echo "==> layout"
"$REPO/tools/layout.sh" "$WORK/sd/RAD_PRG" prg --prg-dir "$WORK/prg" "${DATA[@]}"
"$REPO/tools/layout.sh" "$WORK/disks" d64 --prg-dir "$WORK/prg" "${DATA[@]}"
( cd "$WORK/disks" && zip -qr "$OUT/gpu64-$VERSION-disks.zip" gpu64 )

# ---- SD card overlay --------------------------------------------------
echo "==> SD card"
cp "$OUT/kernel_rad.img" "$WORK/sd/kernel_rad.img"
cp "$REPO/docs/guide/c64u-gpu64.json" "$WORK/sd/c64u-gpu64.json"
cat > "$WORK/sd/GPU64-README.txt" <<TXT
gpu64 $VERSION
Programs are in RAD_PRG/gpu64/, firmware is kernel_rad.img. A game's .reu
(its data) sits next to its .prg; the game loads it by itself.
gpu64 starts by itself on an original C64 and on a C64 Ultimate.
Original C64: press the cartridge button for the RAD menu, open gpu64/.
C64 Ultimate: this card needs only kernel_rad.img. Unzip
gpu64-$VERSION-disks.zip onto the C64U's SD card or USB stick (each game's
.reu stays next to its .d64), MOUNT a .d64 (not Run, not Mount & Run: those
switch the cartridge port off), then LOAD"*",8,1 and RUN. Before a game's
first start, load its .reu into the C64U's REU (file browser: RETURN on the .reu, "Load
in to REU"); the game
copies it onto this card, and later starts need no REU step. Settings in
docs/guide/install.md; c64u-gpu64.json applies them over the C64U's REST API.
https://github.com/<you>/gpu64
TXT
if [ -n "$SDBASE" ]; then
	rsync -a "$SDBASE"/ "$WORK/merged/" 2>/dev/null || { mkdir -p "$WORK/merged"; rsync -a "$SDBASE"/ "$WORK/merged/"; }
	rsync -a "$WORK/sd"/ "$WORK/merged/"
	ZIPSRC="$WORK/merged"
else
	ZIPSRC="$WORK/sd"
fi
( cd "$ZIPSRC" && zip -qr "$OUT/gpu64-$VERSION-sdcard.zip" . )

# ---- checksums --------------------------------------------------------
( cd "$OUT" && sha256sum * > SHA256SUMS )
echo "==> done: $OUT"
ls -la "$OUT" | awk 'NR>1{printf "    %9d  %s\n",$5,$9}'
