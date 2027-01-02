#!/usr/bin/env bash
# SU2b-1 (James 8077934920): a backup on a nearly full disk, with a real filesystem limit (tmpfs),
# not a simulation. (1) Too little space: refused before copying. (2) Space taken after the check
# passed: the copy meets a real ENOSPC, the backup is refused, the partial folder is removed and
# the original saves are unchanged. Needs root or passwordless sudo (CI) to mount the tmpfs.
# Created By Shane BlackbuRn
set -euo pipefail
cd "$(dirname "$0")/../.."
SUDO=""
[ "$(id -u)" -eq 0 ] || SUDO="sudo -n"
W=$(mktemp -d "${TMPDIR:-/tmp}/rbsb-space.XXXXXX")
cleanup() { $SUDO umount "$W/small" 2>/dev/null || true; $SUDO umount "$W/tiny" 2>/dev/null || true; rm -rf "$W"; }
trap cleanup EXIT
mkdir -p "$W/data/saves" "$W/small" "$W/tiny"
head -c 600000 /dev/urandom | base64 -w0 > "$W/data/saves/slot_1.rbsbsave"
echo "[display]" > "$W/data/settings.cfg"
sums_before=$(cd "$W/data" && find . -type f -exec sha256sum {} + | sort; stat -c '%n %a %.9Y' saves/* settings.cfg)
$SUDO mount -t tmpfs -o "size=1m,uid=$(id -u),gid=$(id -g),mode=0700" tmpfs "$W/tiny"
$SUDO mount -t tmpfs -o "size=3m,uid=$(id -u),gid=$(id -g),mode=0700" tmpfs "$W/small"
fail=0
expect() { if [ "$1" = "$2" ]; then echo "  ok   $3"; else echo "  FAIL $3 (expected '$2', got '$1')"; fail=1; fi; }
probe() { set +e; godot --headless --path . --script res://tools/su2/snapshot_probe.gd -- "$@" 2>&1 | grep -o 'SNAPSHOT_RESULT [a-z_]*' | head -1; set -e; }

expect "$(probe "$W/data" "$W/tiny")" "SNAPSHOT_RESULT low_space" "1 MiB free: refused by the free-space check"
expect "$(ls -A "$W/tiny" | wc -l)" "0" "nothing was written to the small disk"
expect "$(probe "$W/data" "$W/small" --fill-after-check)" "SNAPSHOT_RESULT io_failed" "space taken after the check: the copy meets a real ENOSPC and is refused"
expect "$(ls -A "$W/small")" "filler.bin" "the partial backup folder was removed (only the filler remains)"
rm -f "$W/small/filler.bin"
expect "$(probe "$W/data" "$W/small")" "SNAPSHOT_RESULT ok" "with the space back, the same backup succeeds"
sums_after=$(cd "$W/data" && find . -type f -exec sha256sum {} + | sort; stat -c '%n %a %.9Y' saves/* settings.cfg)
expect "$( [ "$sums_before" = "$sums_after" ] && echo same || echo changed)" same "the original saves are unchanged (bytes, modes, times)"
[ $fail -eq 0 ] && echo "SU2b snapshot on a nearly full disk: all checks passed" || { echo "SU2b snapshot on a nearly full disk: FAILED"; exit 1; }
