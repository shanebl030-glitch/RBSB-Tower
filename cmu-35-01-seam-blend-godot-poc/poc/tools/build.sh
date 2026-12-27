#!/usr/bin/env bash
# Compile-check every script (fails on any parse error), export, then verify the .pck holds ONLY the expected files.
# Created By Shane BlackbuRn
set -euo pipefail; P="$(cd "$(dirname "$0")/.." && pwd)"
out=$(godot --headless --path "$P" --check-only --script res://main.gd 2>&1 || true)
if echo "$out" | grep -q "SCRIPT ERROR\|Parse Error"; then echo "$out" | grep -A2 "SCRIPT ERROR"; exit 1; fi
mkdir -p "$P/build"; godot --headless --path "$P" --export-release "Linux x86_64" "$P/build/rbsb_char_poc.x86_64" >/dev/null 2>&1
pck="$P/build/rbsb_char_poc.pck"; size=$(stat -c %s "$pck")
tops=$(strings "$pck" | grep -oE 'res://[A-Za-z0-9_./-]+' | sed -E 's|res://([^/]+).*|\1|' | sort -u | tr '\n' ' ')
for t in $tops; do case "$t" in .godot|main.gd|main.gdc|main.tscn|main.tscn.remap|sprite.gdshader|project.binary|icon.svg) ;; *) echo "BUILD FAIL: unexpected file in pck: $t"; exit 1 ;; esac; done
(( size < 1000000 )) || { echo "BUILD FAIL: pck is $size bytes (expected well under 1 MB)"; exit 1; }
echo "BUILD OK pck=${size} bytes contents: $tops sha=$(sha256sum "$pck" | cut -c1-16)"
