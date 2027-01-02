#!/usr/bin/env bash
# SU2b-3 / T10 (James 8077934920): restoring saves on a nearly full disk, with a real filesystem
# limit (tmpfs). The whole sandbox (data, backups, set-aside, journal) is on one small tmpfs.
# (1) Too little space for the restore: refused before anything changes.
# (2) Space taken after the checks and the pre-restore snapshot passed: the restore copy meets a
#     real ENOSPC; the transaction is rolled back, the data is exactly as before and nothing is
#     left half-restored.
# (3) With the space back, the same restore succeeds.
# Needs root or passwordless sudo (CI) to mount the tmpfs. Created By Shane BlackbuRn
set -euo pipefail
cd "$(dirname "$0")/../.."
SUDO=""
[ "$(id -u)" -eq 0 ] || SUDO="sudo -n"
W=$(mktemp -d "${TMPDIR:-/tmp}/rbsb-rspace.XXXXXX")
cleanup() { $SUDO umount "$W/fs" 2>/dev/null || true; rm -rf "$W"; }
trap cleanup EXIT
mkdir -p "$W/fs"
$SUDO mount -t tmpfs -o "size=4m,uid=$(id -u),gid=$(id -g),mode=0700" tmpfs "$W/fs"
R="$W/fs"
mkdir -p "$R/data/saves" "$R/backups" "$R/set-aside" "$R/journal"
save() { printf '{"format":"rbsb-tower-save","schema_version":%d,"pad":"%s"}' "$1" "$(head -c 450000 /dev/urandom | base64 -w0)"; }
save 9 > "$R/data/saves/slot_1.rbsbsave"
echo "[display]" > "$R/data/settings.cfg"
fail=0
expect() { if [ "$1" = "$2" ]; then echo "  ok   $3"; else echo "  FAIL $3 (expected '$2', got '$1')"; fail=1; fi; }
probe() { set +e; godot --headless --path . --script res://tools/su2/restore_probe.gd -- "$R" "$@" 2>&1 | grep -E '^(SNAPSHOT|RESTORE_RESULT) ' | head -1; set -e; }
state() { (cd "$R/data" && find . -type f -exec sha256sum {} + | sort; stat -c '%n %a %.9Y' saves/* settings.cfg); }

S=$(probe snapshot | sed -n 's/^SNAPSHOT //p')
[ -d "$S" ] || { echo "  FAIL could not take S"; exit 1; }
save 10 > "$R/data/saves/slot_1.rbsbsave"   # the newer version's tower, which the target cannot read
before=$(state)

dd if=/dev/zero of="$R/hog.bin" bs=4096 count=$(( ($(df --output=avail -B1 "$R" | tail -1) - 400000) / 4096 )) 2>/dev/null
expect "$(probe restore "$S" | awk '{print $1, $2}')" "RESTORE_RESULT low_space" "(1) too little space: refused by the free-space check"
expect "$(state)" "$before" "(1) data unchanged"
expect "$(ls "$R/set-aside" | wc -l)" "0" "(1) nothing set aside"
rm -f "$R/hog.bin"

out=$(probe restore "$S" --fill-during-restore)
expect "$(awk '{print $1}' <<<"$out")" "RESTORE_RESULT" "(2) the probe ran"
expect "$(awk '{print $2}' <<<"$out")" "io_failed" "(2) a real ENOSPC during the restore copy is reported"
grep -q "Nothing was changed" <<<"$out" && echo "  ok   (2) reported as nothing changed" || { echo "  FAIL (2) message: $out"; fail=1; }
expect "$(state)" "$before" "(2) data exactly as before (bytes, modes, times)"
expect "$(ls -A "$R/journal" | wc -l)" "0" "(2) the journal was recovered and closed"
expect "$(find "$R/data" -name '.rbsb-restore-*' | wc -l)" "0" "(2) no half-restored staging file left"
expect "$(find "$R/set-aside" -type f | wc -l)" "0" "(2) nothing left in a set-aside folder"
rm -f "$R/filler.bin"

expect "$(probe restore "$S" | awk '{print $1, $2}')" "RESTORE_RESULT ok" "(3) with the space back, the restore succeeds"
expect "$(head -c 60 "$R/data/saves/slot_1.rbsbsave" | grep -o '"schema_version":9')" '"schema_version":9' "(3) the older tower is back"
expect "$(find "$R/set-aside" -name slot_1.rbsbsave | wc -l)" "1" "(3) the newer tower is kept aside"
[ $fail -eq 0 ] && echo "SU2b restore on a nearly full disk: all checks passed" || { echo "SU2b restore on a nearly full disk: FAILED"; exit 1; }
