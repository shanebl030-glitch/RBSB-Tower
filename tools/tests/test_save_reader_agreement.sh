#!/usr/bin/env bash
# SU2b-2 / T8 (SAFE-UPDATES-DESIGN §6.3): the readers the updater relies on agree with the real
# Load result, on the whole corpus (formats 1–9, mid-journey, damaged, truncated, empty, overlap,
# newer, oversized), through the updater's own classifier (copy, throwaway home, time limit).
# - The legacy build 6526a9b (D6): its executable is rebuilt from that commit with the pinned
#   Godot (exports are reproducible) and read with `--save-info`. Its Load result comes from its
#   own SaveStore.load_slot, run in a checkout of that commit.
# - This build: the exported executable with `--check-save`, against this checkout's load_slot.
# Also checks that the real data folder of this user is not written. Created By Shane BlackbuRn
set -euo pipefail
cd "$(dirname "$0")/../.."
ROOT=$(pwd)
W=$(mktemp -d "${TMPDIR:-/tmp}/rbsb-agree.XXXXXX")
cleanup() { git -C "$ROOT" worktree remove --force "$W/old" >/dev/null 2>&1 || true; rm -rf "$W"; }
trap cleanup EXIT
LEGACY=6526a9b8ce2450f591382757326acaf3c38368dc
# A shallow CI checkout lacks the legacy commit: fetch just that commit (build-time only).
git cat-file -e "$LEGACY^{commit}" 2>/dev/null || git fetch -q --depth=1 origin "$LEGACY"
# The harness's own Godot runs (corpus writer, probes) log into a data folder of their own, so the
# real one below can only be written by a reader that escaped its throwaway folder.
H="$W/harness-data"
mkdir -p "$H/godot"
# Exports need the installed export templates, which Godot finds under XDG_DATA_HOME: linked, read only.
ln -s "${XDG_DATA_HOME:-$HOME/.local/share}/godot/export_templates" "$H/godot/export_templates"
hgodot() { XDG_DATA_HOME="$H" godot "$@"; }
fail=0
compare() { # $1 label, $2 classify output, $3 load output
	local n=0
	while read -r _ name verdict; do
		n=$((n + 1))
		load=$(grep "^LOAD $name " <<<"$3" | awk '{print $3}')
		want=$([ "$load" = ok ] && echo openable || echo refused)
		# A refusal must be a protocol-conforming verdict (James 8080338494 #1): damaged (the
		# reader's refusal with its documented exit status), or empty/unsupported (decided
		# before the reader runs). "unreadable" would mean the real reader broke its protocol.
		case "$verdict" in openable) got=openable ;; damaged|empty|unsupported) got=refused ;; *) got="$verdict" ;; esac
		if [ "$got" = "$want" ] && [ -n "$load" ]; then echo "  ok   $1 $name: $verdict (Load: $load)"; else echo "  FAIL $1 $name: $verdict, but Load says '$load'"; fail=1; fi
	done < <(grep '^CLASSIFY ' <<<"$2")
	local want_n
	want_n=$(ls "$W/corpus" | wc -l)
	[ "$n" -eq "$want_n" ] && [ "$n" -gt 0 ] || { echo "  FAIL $1: $n of $want_n files classified"; fail=1; }
}

hgodot --headless --path . --script res://tools/su2/write_corpus.gd -- "$W/corpus" | grep CORPUS
real_data="$HOME/.local/share/RBSB-Tower"
before=$(ls -la --time-style=full-iso "$real_data/logs" 2>/dev/null || true)

echo "== legacy $LEGACY (save-info)"
git worktree add -q --detach "$W/old" "$LEGACY"
cp tools/su2/load_probe.gd "$W/old/load_probe.gd"
hgodot --headless --path "$W/old" --import >/dev/null 2>&1 || true
mkdir -p "$W/old-exe"
hgodot --headless --path "$W/old" --export-release "Linux x86_64" "$W/old-exe/RBSB-Tower.x86_64" >"$W/old-export.log" 2>&1 || { echo "  FAIL exporting $LEGACY:"; tail -5 "$W/old-export.log"; exit 1; }
[ -x "$W/old-exe/RBSB-Tower.x86_64" ] || { echo "  FAIL could not build the $LEGACY executable"; exit 1; }
old_load=$(hgodot --headless --path "$W/old" --script res://load_probe.gd -- "$W/corpus" 2>/dev/null | grep '^LOAD ')
old_cls=$(hgodot --headless --path . --script res://tools/su2/classify_probe.gd -- save-info 9 "$W/corpus" "$W/old-exe/RBSB-Tower.x86_64" 2>/dev/null)
compare "$LEGACY" "$old_cls" "$old_load"

echo "== this build (check-save)"
mkdir -p "$W/new-exe"
hgodot --headless --path . --export-release "Linux x86_64" "$W/new-exe/RBSB-Tower.x86_64" >"$W/new-export.log" 2>&1 || { echo "  FAIL exporting this build:"; tail -5 "$W/new-export.log"; exit 1; }
new_load=$(hgodot --headless --path . --script res://tools/su2/load_probe.gd -- "$W/corpus" 2>/dev/null | grep '^LOAD ')
new_cls=$(hgodot --headless --path . --script res://tools/su2/classify_probe.gd -- check-save 9 "$W/corpus" "$W/new-exe/RBSB-Tower.x86_64" 2>/dev/null)
compare "this build" "$new_cls" "$new_load"

after=$(ls -la --time-style=full-iso "$real_data/logs" 2>/dev/null || true)
[ "$before" = "$after" ] && echo "  ok   the real data folder's logs were not written by either reader" || { echo "  FAIL the real data folder changed"; fail=1; }
[ $fail -eq 0 ] && echo "SU2b reader agreement: all checks passed" || { echo "SU2b reader agreement: FAILED"; exit 1; }
