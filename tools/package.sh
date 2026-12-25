#!/usr/bin/env bash
# Packages the exported builds in build/ into versioned, reproducible test-candidate archives.
# Usage: tools/package.sh            (run tools/build.sh first)
#        RBSB_CANDIDATE=p3.1-test RBSB_GAME_COMMIT=<reviewed commit> tools/package.sh
#          names the archive for a slice test candidate and records the reviewed game commit
#          in TEST-NOTES.txt (the game files must come from that commit's code).
# Output: dist/RBSB-Tower-<version>-<candidate>-<commit>-linux-x86_64.tar.gz,
#         dist/SHA256SUMS.txt
# Archives use fixed file order, ownership and timestamps (the commit time), so the same build
# produces byte-identical archives.
set -euo pipefail
cd "$(dirname "$0")/.."
VERSION="$(sed -n 's/^config\/version="\(.*\)"/\1/p' project.godot)"
COMMIT="$(git rev-parse --short=12 HEAD 2>/dev/null || echo unknown)"
STAMP="$(git log -1 --format=%cI 2>/dev/null || date -u +%Y-%m-%dT%H:%M:%SZ)"
ENGINE="4.7.2-stable"
CANDIDATE="${RBSB_CANDIDATE:-candidate}"
GAMECOMMIT="${RBSB_GAME_COMMIT:-$COMMIT}"
case "$CANDIDATE" in *[!a-z0-9.-]*|"") echo "error: RBSB_CANDIDATE must be [a-z0-9.-]" >&2; exit 1 ;; esac
for f in build/linux/RBSB-Tower.x86_64 build/linux/RBSB-Tower.pck; do
  test -s "$f" || { echo "error: missing $f - run tools/build.sh first" >&2; exit 1; }
done
rm -rf dist && mkdir -p dist/stage

stage() { # stage <dir-name> <platform-build-dir> <readme-template>
  local d="dist/stage/$1"
  mkdir -p "$d"
  cp "build/$2"/* "$d/"
  cp CHANGELOG.md "$d/"
  local subst=(-e "s/@VERSION@/$VERSION/g" -e "s/@COMMIT@/$COMMIT/g" -e "s/@ENGINE@/$ENGINE/g" -e "s/@GAMECOMMIT@/$GAMECOMMIT/g" -e "s/@CANDIDATE@/$CANDIDATE/g")
  sed "${subst[@]}" "$3" > "$d/README.txt"
  sed "${subst[@]}" tools/package/TEST-NOTES.txt > "$d/TEST-NOTES.txt"
  "${GODOT:-godot}" --headless --script tools/package/notices.gd -- "$d/THIRD-PARTY-NOTICES.txt" >/dev/null 2>&1
  test -s "$d/THIRD-PARTY-NOTICES.txt" || { echo "error: could not write THIRD-PARTY-NOTICES.txt" >&2; exit 1; }
  # The engine's own listing of the files inside the pack (for the asset gate and reviewers),
  # made from an empty folder so nothing outside the pack can appear in it.
  local empty pck_abs out_abs
  empty="$(mktemp -d)"; pck_abs="$(pwd)/$d/RBSB-Tower.pck"; out_abs="$(pwd)/$d/PCK-CONTENTS.txt"
  (cd "$empty" && "${GODOT:-godot}" --headless --script "$OLDPWD/tools/package/pck_contents.gd" -- "$pck_abs" "$out_abs" >/dev/null 2>&1)
  rmdir "$empty"
  grep -q "^# sha256 " "$d/PCK-CONTENTS.txt" || { echo "error: could not list the pack contents" >&2; exit 1; }
  install -m 0755 tools/package/play-test-profile.sh "$d/play-test-profile.sh"
  install -m 0755 tools/package/bench-this-pc.sh "$d/bench-this-pc.sh"
  install -m 0755 tools/package/install-desktop-entry.sh "$d/install-desktop-entry.sh"
  install -m 0755 tools/package/backup-my-saves.sh "$d/backup-my-saves.sh"
  install -m 0755 tools/package/copy-saves-to-test-profile.sh "$d/copy-saves-to-test-profile.sh"
  install -m 0755 tools/package/find-my-saves.sh "$d/find-my-saves.sh"
  install -m 0644 tools/package/save-locations.sh "$d/save-locations.sh"
  install -m 0644 packaging/rbsb-tower.svg "$d/rbsb-tower.svg"
  (cd "$d" && sha256sum RBSB-Tower.* backup-my-saves.sh bench-this-pc.sh copy-saves-to-test-profile.sh find-my-saves.sh install-desktop-entry.sh play-test-profile.sh save-locations.sh rbsb-tower.svg \
    README.txt TEST-NOTES.txt THIRD-PARTY-NOTICES.txt PCK-CONTENTS.txt CHANGELOG.md > SHA256SUMS.txt)
  find "$d" -exec touch -h -d "$STAMP" {} +
}

L="RBSB-Tower-$VERSION-$CANDIDATE-$COMMIT-linux-x86_64"
stage "$L" linux tools/package/README-linux.txt
chmod 0755 "dist/stage/$L/RBSB-Tower.x86_64"
touch -h -d "$STAMP" dist/stage

tar -C dist/stage --sort=name --owner=0 --group=0 --numeric-owner --mtime="$STAMP" \
  --format=gnu -cf - "$L" | gzip -9 -n > "dist/$L.tar.gz"
rm -rf dist/stage
(cd dist && sha256sum ./*.tar.gz | sed 's# \./# #' > SHA256SUMS.txt)
echo "Packaged RBSB-Tower $VERSION (commit $COMMIT):"
cat dist/SHA256SUMS.txt
