#!/usr/bin/env bash
# Reproducible export of RBSB-Tower release builds.
# Usage: tools/build.sh   (Linux x86_64 - the only target platform: Linux Mint)
# Requires Godot 4.7.2-stable on PATH as `godot` (or set GODOT=/path/to/godot) and the
# matching 4.7.2.stable export templates installed.
set -euo pipefail
cd "$(dirname "$0")/.."
GODOT="${GODOT:-godot}"
VERSION="$(sed -n 's/^config\/version="\(.*\)"/\1/p' project.godot)"
EXPECTED_ENGINE="4.7.2.stable"

engine="$("$GODOT" --headless --version | tr -d '\r')"
case "$engine" in
  "$EXPECTED_ENGINE"*) ;;
  *) echo "error: expected Godot $EXPECTED_ENGINE, found $engine" >&2; exit 1 ;;
esac

# The exported game names its commit (James 8147417833): a stamp written just for the export and
# always removed afterwards (git-ignored; the repository never holds one). BuildInfo reads it.
STAMP_FILE=data/build_info.json
commit="$(git rev-parse --short=12 HEAD 2>/dev/null || true)"
if [[ "$commit" =~ ^[0-9a-f]{12}$ ]]; then
  dirty=false
  [[ -z "$(git status --porcelain --untracked-files=no 2>/dev/null)" ]] || dirty=true
  trap 'rm -f "$STAMP_FILE"' EXIT
  printf '{"commit": "%s", "dirty": %s}\n' "$commit" "$dirty" > "$STAMP_FILE"
  echo "Stamping build $commit (local changes: $dirty)"
else
  echo "warning: not a git checkout; the build will say it has no recorded commit" >&2
fi

"$GODOT" --headless --path . --import >/dev/null 2>&1 || true

export_one() {
  local preset="$1" dir="$2" file="$3"
  rm -rf "build/$dir"
  mkdir -p "build/$dir"
  "$GODOT" --headless --path . --export-release "$preset" "build/$dir/$file"
  test -s "build/$dir/$file"
  test -s "build/$dir/${file%.*}.pck"
}

rm -rf build/windows # left over from builds before the Linux-only decision
export_one "Linux x86_64" linux RBSB-Tower.x86_64
chmod +x build/linux/RBSB-Tower.x86_64
# Regenerate checksums for whatever is in build/ now, so the file can never describe an older export.
(cd build && find . -type f ! -name SHA256SUMS.txt -printf '%P\n' | sort | xargs -r sha256sum > SHA256SUMS.txt)
echo "Exported RBSB-Tower $VERSION with $engine"
cat build/SHA256SUMS.txt
