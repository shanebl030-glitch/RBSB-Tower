#!/usr/bin/env bash
# Packages the exported builds in build/ into versioned, reproducible test-candidate archives.
# Usage: tools/package.sh            (run tools/build.sh first)
# Output: dist/RBSB-Tower-<version>-candidate-<commit>-linux-x86_64.tar.gz, ...-windows-x86_64.zip,
#         dist/SHA256SUMS.txt
# Archives use fixed file order, ownership and timestamps (the commit time), so the same build
# produces byte-identical archives.
set -euo pipefail
cd "$(dirname "$0")/.."
VERSION="$(sed -n 's/^config\/version="\(.*\)"/\1/p' project.godot)"
COMMIT="$(git rev-parse --short=12 HEAD 2>/dev/null || echo unknown)"
STAMP="$(git log -1 --format=%cI 2>/dev/null || date -u +%Y-%m-%dT%H:%M:%SZ)"
ENGINE="4.7.2-stable"
for f in build/linux/RBSB-Tower.x86_64 build/linux/RBSB-Tower.pck build/windows/RBSB-Tower.exe build/windows/RBSB-Tower.pck; do
  test -s "$f" || { echo "error: missing $f - run tools/build.sh first" >&2; exit 1; }
done
rm -rf dist && mkdir -p dist/stage

stage() { # stage <dir-name> <platform-build-dir> <readme-template>
  local d="dist/stage/$1"
  mkdir -p "$d"
  cp "build/$2"/* "$d/"
  cp CHANGELOG.md "$d/"
  sed -e "s/@VERSION@/$VERSION/g" -e "s/@COMMIT@/$COMMIT/g" -e "s/@ENGINE@/$ENGINE/g" "$3" > "$d/README.txt"
  (cd "$d" && sha256sum RBSB-Tower.* > SHA256SUMS.txt)
  find "$d" -exec touch -h -d "$STAMP" {} +
}

L="RBSB-Tower-$VERSION-candidate-$COMMIT-linux-x86_64"
W="RBSB-Tower-$VERSION-candidate-$COMMIT-windows-x86_64"
stage "$L" linux tools/package/README-linux.txt
chmod 0755 "dist/stage/$L/RBSB-Tower.x86_64"
stage "$W" windows tools/package/README-windows.txt
touch -h -d "$STAMP" dist/stage

tar -C dist/stage --sort=name --owner=0 --group=0 --numeric-owner --mtime="$STAMP" \
  --format=gnu -cf - "$L" | gzip -9 -n > "dist/$L.tar.gz"
(cd dist/stage && find "$W" -print | LC_ALL=C sort | TZ=UTC zip -X -9 -q -@ "../$W.zip")
rm -rf dist/stage
(cd dist && sha256sum ./*.tar.gz ./*.zip | sed 's# \./# #' > SHA256SUMS.txt)
echo "Packaged RBSB-Tower $VERSION (commit $COMMIT):"
cat dist/SHA256SUMS.txt
