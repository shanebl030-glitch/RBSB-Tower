#!/usr/bin/env bash
# SU2b-0 (James 8077934920 point 3): two bind mounts of one filesystem share a device number, so a
# device check alone cannot catch them, and rename(2) between them fails with EXDEV. Plain
# `mv -n` then silently copies and exits 0 (the control below proves it here); the updater's
# rename must refuse and leave the source in place, with nothing copied.
# Needs root or passwordless sudo (CI) to create the bind mount; the probe itself runs as the
# invoking user. Created By Shane BlackbuRn
set -euo pipefail
cd "$(dirname "$0")/../.."
SUDO=""
[ "$(id -u)" -eq 0 ] || SUDO="sudo -n"
W=$(mktemp -d "${TMPDIR:-/tmp}/rbsb-bind.XXXXXX")
cleanup() { $SUDO umount "$W/b" 2>/dev/null || true; rm -rf "$W"; }
trap cleanup EXIT
mkdir -p "$W/a" "$W/b"
$SUDO mount --bind "$W/a" "$W/b"
fail=0
expect() { if [ "$1" = "$2" ]; then echo "  ok   $3"; else echo "  FAIL $3 (expected '$2', got '$1')"; fail=1; fi; }

[ "$(stat -c %d "$W/a")" = "$(stat -c %d "$W/b")" ] && echo "  ok   both mounts report the same device number" \
	|| { echo "  FAIL setup: different device numbers"; fail=1; }
mkdir "$W/a/control"
ino=$(stat -c %i "$W/a/control")
mv -n -T "$W/a/control" "$W/b/control-moved"
expect "$( [ "$(stat -c %i "$W/b/control-moved")" != "$ino" ] && echo copied || echo renamed)" copied \
	"control: plain mv -n copies across the bind mount and exits 0"

mkdir "$W/a/src"
echo data > "$W/a/src/f"
set +e
out=$(godot --headless --path . --script res://tools/su2/rename_probe.gd -- "$W/a/src" "$W/b/dst" 2>&1)
set -e
# Any refusal will do: mv's message is localised, so the cause is not parsed (it reads EXDEV).
r=$(echo "$out" | grep -o 'RENAME_RESULT.*' | head -1)
expect "$( [ -n "$r" ] && [ "$r" != "RENAME_RESULT OK" ] && echo refused || echo "$r")" refused "the updater's rename refuses ($r)"
expect "$( [ -f "$W/a/src/f" ] && echo present || echo missing)" present "the source is untouched"
expect "$( [ -e "$W/a/dst" ] && echo copied || echo absent)" absent "nothing was copied"

mkdir "$W/a/same"
set +e
out=$(godot --headless --path . --script res://tools/su2/rename_probe.gd -- "$W/a/same" "$W/a/same-moved" 2>&1)
set -e
expect "$(echo "$out" | grep -o 'RENAME_RESULT.*' | head -1)" "RENAME_RESULT OK" "a rename within one mount works"

[ $fail -eq 0 ] && echo "SU2b rename across bind mounts: all checks passed" || { echo "SU2b rename across bind mounts: FAILED"; exit 1; }
