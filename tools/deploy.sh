#!/usr/bin/env bash
# Copyright (c) 2026 Honza Slesinger. GPL-3.0-or-later (see LICENSE).
#
# deploy.sh - put this tree's programs on a RAD SD card and/or a C64 Ultimate,
# in the layout tools/layout.sh defines (the same one a release ships).
#
#   tools/deploy.sh --sd /media/you/RADCARD           # RAD card, mounted on the PC
#   tools/deploy.sh --c64u 192.168.1.65               # C64U over FTP
#   tools/deploy.sh --c64u 192.168.1.65 --drive USB0  # ... onto its USB stick
#   tools/deploy.sh --sd ... --c64u ... --with-dev    # also the hardware probes
#
# RAD card (--sd):
#   RAD_PRG/gpu64/   replaced as a whole with the prg layout, game data
#                    (quake.reu, stunts.reu) next to each game, then verified.
#   RAD_PRG/*gpu64*.prg   old flat copies from before the layout: removed.
#                    Nothing else in RAD_PRG is touched.
#   REU/stunts.reu, REU/quake.reu   where game data used to live: removed.
#   The firmware is tools/build.sh's job (SDCARD=... tools/build.sh).
#
# C64 Ultimate (--c64u):
#   <drive>/gpu64/   replaced as a whole with the d64 layout, every file read
#                    back and compared. <drive> is --drive (SD, USB0, USB1),
#                    else the drive that already has a gpu64/ folder, else
#                    the first of SD, USB0, USB1 present. Game data goes next
#                    to each .d64; load it into the C64U's REU before the
#                    first start, and the game copies it onto gpu64's card.
#                    quake.reu is 14 MB: its first upload takes a few
#                    minutes over FTP, later runs skip it if unchanged.
#
# It does NOT assemble anything: run tools/examples.sh and tools/testprg.sh
# first. Do not name your own programs gpu64*: those are pruned from RAD_PRG.
set -euo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SD=""; C64U=""; DRIVE=""; DEV=()
while [ $# -gt 0 ]; do
	case "$1" in
	--sd) SD="$2"; shift 2;;
	--c64u) C64U="$2"; shift 2;;
	--drive) DRIVE="$2"; shift 2;;
	--with-dev) DEV=(--with-dev); shift;;
	-h|--help) sed -n 2,30p "$0"; exit 0;;
	*) echo "unknown option $1" >&2; exit 2;;
	esac
done
[ -n "$SD$C64U" ] || { echo "usage: tools/deploy.sh [--sd MOUNT] [--c64u HOST [--drive SD|USB0|USB1]] [--with-dev]" >&2; exit 2; }

WORK="$(mktemp -d)"; trap 'rm -rf "$WORK"' EXIT

if [ -n "$SD" ]; then
	[ -d "$SD/RAD_PRG" ] || { echo "error: $SD/RAD_PRG missing -- is this a mounted RAD card?" >&2; exit 1; }
	"$REPO/tools/layout.sh" "$WORK/prg" prg "${DEV[@]}"
	echo "==> RAD card $SD"
	rm -rf "$SD/RAD_PRG/gpu64"
	cp -r "$WORK/prg/gpu64" "$SD/RAD_PRG/gpu64"
	n=0
	for f in "$SD"/RAD_PRG/*; do
		[ -f "$f" ] || continue
		case "$(basename "$f")" in *[Gg][Pp][Uu]64*.[Pp][Rr][Gg]) rm -f "$f"; n=$((n+1));; esac
	done
	[ $n -gt 0 ] && echo "    removed $n old flat gpu64*.prg from RAD_PRG/"
	for b in quake.reu stunts.reu; do
		[ -f "$SD/REU/$b" ] && { rm -f "$SD/REU/$b"; echo "    removed REU/$b (game data now sits next to the game)"; }
	done
	rmdir "$SD/REU" 2>/dev/null || true
	sync
	diff -r "$WORK/prg/gpu64" "$SD/RAD_PRG/gpu64" >/dev/null || { echo "error: RAD_PRG/gpu64 does not match after copy" >&2; exit 1; }
	echo "    RAD_PRG/gpu64 verified"
fi

if [ -n "$C64U" ]; then
	"$REPO/tools/layout.sh" "$WORK/d64" d64 "${DEV[@]}"
	echo "==> C64 Ultimate $C64U"
	python3 - "$C64U" "$DRIVE" "$WORK/d64/gpu64" <<'PY'
import ftplib, io, os, sys
host, drive, local = sys.argv[1], sys.argv[2], sys.argv[3]
ftp = ftplib.FTP(host, timeout=30); ftp.login()
top = [os.path.basename(p) for p in ftp.nlst("/")]
def has(path):
    try: ftp.nlst(path); return True
    except ftplib.error_perm: return False
if not drive:
    withg = [d for d in ("SD", "USB0", "USB1") if d in top and "gpu64" in [os.path.basename(p) for p in ftp.nlst("/" + d)]]
    if len(withg) > 1:
        sys.exit("error: gpu64/ exists on %s -- pick one with --drive" % " and ".join(withg))
    drive = withg[0] if withg else next((d for d in ("SD", "USB0", "USB1") if d in top), None)
    if not drive: sys.exit("error: no SD or USB drive on the C64U")
if drive not in top: sys.exit("error: /%s not present on the C64U" % drive)
root = "/%s/gpu64" % drive
# Sync, not replace: the C64U refuses to delete or overwrite a mounted image,
# so only files that differ are written, and only files the layout no longer
# has are removed.
def listing(path):
    out = {}
    try:
        lines = []; ftp.retrlines("LIST " + path, lines.append)
    except ftplib.error_perm:
        return None
    for l in lines:
        out[l.split(None, 8)[-1]] = l.startswith("d")
    return out
def fetch(path):
    buf = io.BytesIO(); ftp.retrbinary("RETR " + path, buf.write); return buf.getvalue()
def rmtree(path):
    for name, isdir in (listing(path) or {}).items():
        (rmtree if isdir else ftp.delete)(path + "/" + name)
    ftp.rmd(path)
want = {}
for d, subs, fs in os.walk(local):
    rel = os.path.relpath(d, local)
    want[os.path.normpath(rel)] = {f: open(os.path.join(d, f), "rb").read() for f in fs}
    for s in subs: pass
stale = []; written = 0; locked = []
for rel in sorted(want):
    rpath = root if rel == "." else root + "/" + rel
    have = listing(rpath)
    if have is None:
        ftp.mkd(rpath); have = {}
    for name, isdir in have.items():
        sub = os.path.normpath(os.path.join(rel, name))
        if isdir and sub not in want: stale.append((rpath + "/" + name, True))
        if not isdir and name not in want[rel]: stale.append((rpath + "/" + name, False))
    for name, data in sorted(want[rel].items()):
        p = rpath + "/" + name
        if name in have and fetch(p) == data: continue
        try:
            ftp.storbinary("STOR " + p, io.BytesIO(data)); written += 1
        except ftplib.error_perm:
            locked.append(p); continue
        if fetch(p) != data: sys.exit("error: %s differs after upload" % p)
for p, isdir in stale:
    try:
        (rmtree if isdir else ftp.delete)(p); print("    removed", p)
    except ftplib.error_perm:
        locked.append(p)
ftp.quit()
n = sum(len(v) for v in want.values())
print("    %s: %d files, %d written, the rest already current" % (root, n, written))
if locked:
    sys.exit("error: the C64U refused %s -- probably a mounted image. Unmount it (drive menu) and run again." % ", ".join(locked))
PY
fi
echo "==> done"
