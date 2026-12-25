#!/usr/bin/env bash
# Regression test for tools/package/backup-my-saves.sh and copy-saves-to-test-profile.sh, in
# throwaway home folders with synthetic save files (never anyone's real saves).
# Checks: the real save folder is never changed (every file's SHA-256 and the file list before
# and after), the backup holds every file byte for byte and can be restored, nothing is
# overwritten, awkward folder names work, and the refusals are clean.
# Usage: tools/tests/test_save_scripts.sh      Exit 0 = all checks passed.
# Created By Shane BlackbuRn
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
BACKUP="$ROOT/tools/package/backup-my-saves.sh"
COPY="$ROOT/tools/package/copy-saves-to-test-profile.sh"
WORK="$(mktemp -d)"
trap 'chmod -R u+w "$WORK" 2>/dev/null; rm -rf "$WORK"' EXIT
failures=0
ok() { echo "  ok   $1"; }
bad() { echo "  FAIL $1"; failures=$((failures + 1)); }
tree_hash() { (cd "$1" && find . -type f -print0 | sort -z | xargs -0 -r sha256sum | sha256sum | cut -d' ' -f1); }

make_saves() { # make_saves <data dir>
  local d="$1/RBSB-Tower"
  mkdir -p "$d/saves" "$d/logs"
  printf 'RBSBSAVE synthetic slot 1\n' > "$d/saves/slot_1.rbsbsave"
  printf 'RBSBSAVE synthetic slot 1 previous\n' > "$d/saves/slot_1.rbsbsave.bak"
  head -c 70000 /dev/urandom > "$d/saves/slot_2.rbsbsave"
  printf 'old format copy\n' > "$d/saves/slot_2.v7-1.rbsbsave"
  printf '[display]\nfullscreen=false\n' > "$d/settings.cfg"
  printf 'log line\n' > "$d/logs/godot.log"
}

pkg() { # pkg <dir>: a fake extracted package folder holding the two scripts
  mkdir -p "$1"
  install -m 0755 "$BACKUP" "$COPY" "$1/"
}

echo "backup-my-saves.sh"
H="$WORK/home one"; mkdir -p "$H"
make_saves "$H/.local/share"
before="$(tree_hash "$H/.local/share/RBSB-Tower")"
P="$WORK/pkg dir \$x 'q'"; pkg "$P"
out="$(cd "$P" && HOME="$H" XDG_DATA_HOME= ./backup-my-saves.sh 2>&1)"; code=$?
[[ $code == 0 ]] && ok "backup succeeds" || bad "backup failed ($code): $out"
[[ "$(tree_hash "$H/.local/share/RBSB-Tower")" == "$before" ]] && ok "the save folder is unchanged" || bad "the save folder changed"
shopt -s nullglob
arch=("$H"/RBSB-Tower-backups/RBSB-Tower-saves-*.tar.gz)
[[ ${#arch[@]} == 1 ]] && ok "one backup archive in ~/RBSB-Tower-backups" || bad "expected one archive, got ${#arch[@]}"
if [[ ${#arch[@]} == 1 ]]; then
  [[ -s "${arch[0]}.sha256" ]] && (cd "$(dirname "${arch[0]}")" && sha256sum -c --quiet "$(basename "${arch[0]}").sha256") \
    && ok "the archive has a matching .sha256" || bad "archive checksum missing or wrong"
  [[ -s "${arch[0]%.tar.gz}.MANIFEST.txt" ]] && grep -q "slot_2.v7-1.rbsbsave" "${arch[0]%.tar.gz}.MANIFEST.txt" \
    && ok "a manifest lists every file" || bad "manifest missing or incomplete"
  R="$WORK/restore"; mkdir -p "$R"
  tar -xzf "${arch[0]}" -C "$R"
  [[ "$(tree_hash "$R/RBSB-Tower")" == "$before" ]] && ok "restoring the archive gives back every file byte for byte" || bad "restore differs"
  [[ "$(stat -c %a "${arch[0]}")" == 600 ]] && ok "the archive is private (mode 600)" || bad "archive mode $(stat -c %a "${arch[0]}")"
  echo "$out" | grep -q "Verified" && ok "says it verified the backup" || bad "no verification message: $out"
fi
sleep 1.1
out2="$(cd "$P" && HOME="$H" XDG_DATA_HOME= ./backup-my-saves.sh 2>&1)"; code=$?
arch=("$H"/RBSB-Tower-backups/RBSB-Tower-saves-*.tar.gz)
[[ $code == 0 && ${#arch[@]} == 2 ]] && ok "a second backup is added, the first is kept" || bad "second backup: code $code, ${#arch[@]} archives: $out2"
# XDG_DATA_HOME is honoured, like the game.
X="$WORK/xdg home"; mkdir -p "$X/data"; make_saves "$X/data"
out="$(cd "$P" && HOME="$X" XDG_DATA_HOME="$X/data" ./backup-my-saves.sh 2>&1)"; code=$?
arch=("$X"/RBSB-Tower-backups/*.tar.gz)
[[ $code == 0 && ${#arch[@]} == 1 ]] && ok "uses \$XDG_DATA_HOME like the game" || bad "XDG case: $out"
# Nothing to back up.
E="$WORK/empty home"; mkdir -p "$E"
out="$(cd "$P" && HOME="$E" XDG_DATA_HOME= ./backup-my-saves.sh 2>&1)"; code=$?
[[ $code == 1 ]] && echo "$out" | grep -q "No RBSB-Tower saves" && ok "no saves: refuses with a reason" || bad "empty case ($code): $out"
[[ ! -e "$E/RBSB-Tower-backups" ]] && ok "and creates nothing" || bad "created a backup folder for nothing"
# Never writes inside the save folder even if it is read-only.
# (Run as an ordinary user: root ignores the read-only bits, so CI is the real check.)
RO="$WORK/ro home"; mkdir -p "$RO"; make_saves "$RO/.local/share"; chmod -R a-w "$RO/.local/share/RBSB-Tower"
T1="$WORK/tmp-backup"; mkdir -p "$T1"
out="$(cd "$P" && HOME="$RO" XDG_DATA_HOME= TMPDIR="$T1" ./backup-my-saves.sh 2>&1)"; code=$?
[[ $code == 0 ]] && ok "works on a read-only save folder (reads only)" || bad "read-only source ($code): $out"
[[ -z "$(ls -A "$T1")" ]] && ok "leaves no temporary files behind" || bad "temporary files left: $(ls -A "$T1")"
P3="$WORK/pkg three"; pkg "$P3"
out="$(cd "$P3" && HOME="$RO" XDG_DATA_HOME= TMPDIR="$T1" ./copy-saves-to-test-profile.sh 2>&1)"; code=$?
[[ $code == 0 ]] && ok "copies from a read-only save folder" || bad "read-only copy ($code): $out"
unwritable="$(find "$P3/test-profile/RBSB-Tower/saves" ! -perm -u+w 2>/dev/null | head -1)"
[[ -z "$unwritable" ]] && ok "the test-profile copies are writable, so the game can save there" || bad "read-only copy in the test profile: $unwritable"
[[ -z "$(find "$P3/test-profile" -maxdepth 1 -name '.copy-*')" ]] && ok "no half-finished copy folder is left" || bad "a .copy- folder was left"
chmod -R u+w "$RO/.local/share/RBSB-Tower"

echo "copy-saves-to-test-profile.sh"
H2="$WORK/home two"; mkdir -p "$H2"; make_saves "$H2/.local/share"
before="$(tree_hash "$H2/.local/share/RBSB-Tower/saves")"
P2="$WORK/pkg two"; pkg "$P2"
out="$(cd "$P2" && HOME="$H2" XDG_DATA_HOME= ./copy-saves-to-test-profile.sh 2>&1)"; code=$?
[[ $code == 0 ]] && ok "copy succeeds" || bad "copy failed ($code): $out"
[[ "$(tree_hash "$H2/.local/share/RBSB-Tower/saves")" == "$before" ]] && ok "the real saves are unchanged" || bad "real saves changed"
[[ "$(tree_hash "$P2/test-profile/RBSB-Tower/saves")" == "$before" ]] && ok "the test profile holds an exact copy" || bad "copy differs"
[[ ! -e "$P2/test-profile/RBSB-Tower/settings.cfg" ]] && ok "only saves are copied (test settings stay separate)" || bad "copied settings too"
printf 'changed in test\n' > "$P2/test-profile/RBSB-Tower/saves/slot_1.rbsbsave"
out="$(cd "$P2" && HOME="$H2" XDG_DATA_HOME= ./copy-saves-to-test-profile.sh 2>&1)"; code=$?
[[ $code == 1 ]] && echo "$out" | grep -q "already has saves" && ok "refuses to overwrite test saves" || bad "overwrite refusal ($code): $out"
grep -q "changed in test" "$P2/test-profile/RBSB-Tower/saves/slot_1.rbsbsave" && ok "and leaves them alone" || bad "test save overwritten"
out="$(cd "$P2" && HOME="$H2" XDG_DATA_HOME= ./copy-saves-to-test-profile.sh --replace 2>&1)"; code=$?
[[ $code == 0 && "$(tree_hash "$P2/test-profile/RBSB-Tower/saves")" == "$before" ]] && ok "--replace copies afresh" || bad "--replace ($code): $out"
shopt -s nullglob
old=("$P2"/test-profile/RBSB-Tower/saves-replaced-*)
[[ ${#old[@]} == 1 ]] && grep -rq "changed in test" "${old[0]}" && ok "the replaced test saves are kept aside" || bad "replaced test saves not kept"
[[ "$(tree_hash "$H2/.local/share/RBSB-Tower/saves")" == "$before" ]] && ok "the real saves are still unchanged" || bad "real saves changed after --replace"
out="$(cd "$P2" && HOME="$E" XDG_DATA_HOME= ./copy-saves-to-test-profile.sh 2>&1)"; code=$?
[[ $code == 1 ]] && echo "$out" | grep -q "No saves" && ok "no saves: refuses with a reason" || bad "empty copy ($code): $out"
out="$(cd "$P2" && ./copy-saves-to-test-profile.sh --bogus 2>&1)"; code=$?
[[ $code == 1 ]] && ok "unknown option refused" || bad "bad option accepted"

echo
if [[ $failures == 0 ]]; then echo "save scripts: all checks passed"; exit 0; fi
echo "save scripts: $failures check(s) FAILED"; exit 1
