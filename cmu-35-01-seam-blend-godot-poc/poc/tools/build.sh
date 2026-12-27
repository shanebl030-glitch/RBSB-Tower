#!/usr/bin/env bash
# Compile-check every script (fails on any parse error), then export. Created By Shane BlackbuRn
set -euo pipefail; P="$(cd "$(dirname "$0")/.." && pwd)"
out=$(godot --headless --path "$P" --check-only --script res://main.gd 2>&1 || true)
if echo "$out" | grep -q "SCRIPT ERROR\|Parse Error"; then echo "$out" | grep -A2 "SCRIPT ERROR"; exit 1; fi
mkdir -p "$P/build"; godot --headless --path "$P" --export-release "Linux x86_64" "$P/build/rbsb_char_poc.x86_64" >/dev/null 2>&1
echo "BUILD OK $(sha256sum "$P/build/rbsb_char_poc.pck" | cut -c1-16)"
