#!/usr/bin/env bash
# PKG2.2 test helper: puts Ubuntu 22.04's own coreutils 8.32 and util-linux 2.37.2 (the versions
# on Mint 21 / Ubuntu 22.04) into a folder of programs, for tests that must run the old tools on
# this machine. Test use only; nothing here is shipped or committed.
# The packages come from the official Ubuntu archive and are checked against the SHA-256 values
# from the jammy-updates package index (pinned below); a mismatch stops the test.
# Usage: tools/tests/old_coreutils.sh <folder>   prints the folder to put first in PATH.
# Created By Shane BlackbuRn
set -euo pipefail
OUT="${1:?usage: old_coreutils.sh <folder>}"
ARCHIVE="http://archive.ubuntu.com/ubuntu/pool/main"
PKGS=(
  "c/coreutils/coreutils_8.32-4.1ubuntu1.4_amd64.deb 647ae75c608700f7cf144b1076138032ce023680f2d8c16061fb84e3787ae50c"
  "u/util-linux/util-linux_2.37.2-4ubuntu3.6_amd64.deb 9c852ffb8b350157ad938be483c7157627bfd553e93937910ac47280068ff165"
)
mkdir -p "$OUT/debs" "$OUT/root" "$OUT/bin"
for entry in "${PKGS[@]}"; do
  rel="${entry%% *}"; sum="${entry##* }"; deb="$OUT/debs/$(basename "$rel")"
  [ -s "$deb" ] || curl -fsSL --retry 3 -o "$deb" "$ARCHIVE/$rel"
  echo "$sum  $deb" | sha256sum -c --quiet - >&2 || { echo "error: checksum mismatch for $deb" >&2; exit 1; }
  dpkg-deb -x "$deb" "$OUT/root"
done
for f in "$OUT"/root/bin/* "$OUT"/root/usr/bin/*; do
  [ -f "$f" ] && [ -x "$f" ] && ln -sf "$f" "$OUT/bin/$(basename "$f")"
done
"$OUT/bin/mv" --version | head -1 | grep -q " 8\.32$" || { echo "error: not coreutils 8.32" >&2; exit 1; }
echo "$OUT/bin"
