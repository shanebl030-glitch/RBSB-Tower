#!/usr/bin/env bash
# Reproducible export of RBSB-Tower release builds.
# Usage: tools/build.sh [linux|windows|all]   (default: all)
# Requires Godot 4.7.2-stable on PATH as `godot` (or set GODOT=/path/to/godot) and the
# matching 4.7.2.stable export templates installed.
set -euo pipefail
cd "$(dirname "$0")/.."
GODOT="${GODOT:-godot}"
TARGET="${1:-all}"
VERSION="$(sed -n 's/^config\/version="\(.*\)"/\1/p' project.godot)"
EXPECTED_ENGINE="4.7.2.stable"

engine="$("$GODOT" --headless --version | tr -d '\r')"
case "$engine" in
  "$EXPECTED_ENGINE"*) ;;
  *) echo "error: expected Godot $EXPECTED_ENGINE, found $engine" >&2; exit 1 ;;
esac

"$GODOT" --headless --path . --import >/dev/null 2>&1 || true

export_one() {
  local preset="$1" dir="$2" file="$3"
  rm -rf "build/$dir"
  mkdir -p "build/$dir"
  "$GODOT" --headless --path . --export-release "$preset" "build/$dir/$file"
  test -s "build/$dir/$file"
  test -s "build/$dir/${file%.*}.pck"
}

if [[ "$TARGET" == linux || "$TARGET" == all ]]; then
  export_one "Linux x86_64" linux RBSB-Tower.x86_64
  chmod +x build/linux/RBSB-Tower.x86_64
fi
if [[ "$TARGET" == windows || "$TARGET" == all ]]; then
  export_one "Windows x86_64" windows RBSB-Tower.exe
fi
# Regenerate checksums for whatever is in build/ now, so the file can never describe an older export.
(cd build && find . -type f ! -name SHA256SUMS.txt -printf '%P\n' | sort | xargs -r sha256sum > SHA256SUMS.txt)
echo "Exported RBSB-Tower $VERSION with $engine"
cat build/SHA256SUMS.txt
