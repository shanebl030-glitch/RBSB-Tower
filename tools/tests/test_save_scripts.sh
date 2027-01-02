#!/usr/bin/env bash
# Regression test for tools/package/backup-my-saves.sh, copy-saves-to-test-profile.sh and
# find-my-saves.sh, in throwaway home folders with synthetic save files (never anyone's real
# saves). Includes the owner's real situation (James 8061732211): the current tower lives in the
# OLD build's test profile while an older, stale tower sits in the normal profile.
# Checks: the real save folder is never changed (every file's SHA-256 and the file list before
# and after), the backup holds every file byte for byte and can be restored, nothing is
# overwritten, awkward folder names work, and the refusals are clean.
# Usage: tools/tests/test_save_scripts.sh      Exit 0 = all checks passed.
# Created By Shane BlackbuRn
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
BACKUP="$ROOT/tools/package/backup-my-saves.sh"
COPY="$ROOT/tools/package/copy-saves-to-test-profile.sh"
FIND="$ROOT/tools/package/find-my-saves.sh"
LIB="$ROOT/tools/package/save-locations.sh"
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

pkg() { # pkg <dir>: a fake extracted package folder holding the scripts (no game: the scripts
  mkdir -p "$1" # then describe saves by file date, which is what they do if the game cannot run)
  install -m 0755 "$BACKUP" "$COPY" "$1/"
  [[ -f "$FIND" ]] && install -m 0755 "$FIND" "$1/"
  [[ -f "$LIB" ]] && install -m 0644 "$LIB" "$1/"
  return 0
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
out="$(cd "$P3" && HOME="$RO" XDG_DATA_HOME= TMPDIR="$T1" ./copy-saves-to-test-profile.sh --yes 2>&1)"; code=$?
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
[[ $code == 1 && ! -e "$P2/test-profile/RBSB-Tower/saves" ]] && echo "$out" | grep -q -- "--yes" \
  && ok "with nobody to answer, it shows the tower and copies nothing until --yes" || bad "copied without confirmation ($code): $out"
echo "$out" | grep -q "slot_1.rbsbsave" && ok "it lists the slots before asking" || bad "no slot list: $out"
out="$(cd "$P2" && HOME="$H2" XDG_DATA_HOME= ./copy-saves-to-test-profile.sh --yes 2>&1)"; code=$?
[[ $code == 0 ]] && ok "copy succeeds" || bad "copy failed ($code): $out"
[[ "$(tree_hash "$H2/.local/share/RBSB-Tower/saves")" == "$before" ]] && ok "the real saves are unchanged" || bad "real saves changed"
[[ "$(tree_hash "$P2/test-profile/RBSB-Tower/saves")" == "$before" ]] && ok "the test profile holds an exact copy" || bad "copy differs"
[[ ! -e "$P2/test-profile/RBSB-Tower/settings.cfg" ]] && ok "only saves are copied (test settings stay separate)" || bad "copied settings too"
printf 'changed in test\n' > "$P2/test-profile/RBSB-Tower/saves/slot_1.rbsbsave"
out="$(cd "$P2" && HOME="$H2" XDG_DATA_HOME= ./copy-saves-to-test-profile.sh --yes 2>&1)"; code=$?
[[ $code == 1 ]] && echo "$out" | grep -q "already has saves" && ok "refuses to overwrite test saves" || bad "overwrite refusal ($code): $out"
grep -q "changed in test" "$P2/test-profile/RBSB-Tower/saves/slot_1.rbsbsave" && ok "and leaves them alone" || bad "test save overwritten"
out="$(cd "$P2" && HOME="$H2" XDG_DATA_HOME= ./copy-saves-to-test-profile.sh --replace --yes 2>&1)"; code=$?
[[ $code == 0 && "$(tree_hash "$P2/test-profile/RBSB-Tower/saves")" == "$before" ]] && ok "--replace copies afresh" || bad "--replace ($code): $out"
shopt -s nullglob
old=("$P2"/test-profile/RBSB-Tower/saves-replaced-*)
[[ ${#old[@]} == 1 ]] && grep -rq "changed in test" "${old[0]}" && ok "the replaced test saves are kept aside" || bad "replaced test saves not kept"
[[ "$(tree_hash "$H2/.local/share/RBSB-Tower/saves")" == "$before" ]] && ok "the real saves are still unchanged" || bad "real saves changed after --replace"
out="$(cd "$P2" && HOME="$E" XDG_DATA_HOME= ./copy-saves-to-test-profile.sh --yes 2>&1)"; code=$?
[[ $code == 1 ]] && echo "$out" | grep -q "No RBSB-Tower saves" && ok "no saves: refuses with a reason" || bad "empty copy ($code): $out"
out="$(cd "$P2" && ./copy-saves-to-test-profile.sh --bogus 2>&1)"; code=$?
[[ $code == 1 ]] && ok "unknown option refused" || bad "bad option accepted"

echo "owner upgrade: current tower in the OLD build's test profile, stale tower in the normal profile"
# The owner starts the old beta with ./play-test-profile.sh, so the tower he plays is in
# <old build>/test-profile; an earlier, stale tower is in ~/.local/share. Neither may be guessed.
OH="$WORK/owner home"; mkdir -p "$OH"
make_saves "$OH/.local/share"
printf 'STALE tower from an early build\n' > "$OH/.local/share/RBSB-Tower/saves/slot_1.rbsbsave"
touch -d '2026-12-01 10:00' "$OH"/.local/share/RBSB-Tower/saves/*
OLD="$OH/Games/RBSB-Tower-builds/RBSB-Tower-0.2.0-dev-candidate-b393040-linux-x86_64"
NEW="$OH/Games/RBSB-Tower-builds/RBSB-Tower-0.2.0-dev-u4-beta-candidate-5a104d5c9cac-linux-x86_64"
pkg "$OLD"; pkg "$NEW"
make_saves "$OLD/test-profile"
printf 'CURRENT tower, day 41\n' > "$OLD/test-profile/RBSB-Tower/saves/slot_1.rbsbsave"
touch -d '2026-12-24 21:00' "$OLD"/test-profile/RBSB-Tower/saves/*
normal_before="$(tree_hash "$OH/.local/share/RBSB-Tower")"
old_before="$(tree_hash "$OLD/test-profile/RBSB-Tower")"
old_saves="$(tree_hash "$OLD/test-profile/RBSB-Tower/saves")"
out="$(cd "$NEW" && HOME="$OH" XDG_DATA_HOME= ./backup-my-saves.sh 2>&1)"; code=$?
[[ $code == 1 && ! -e "$OH/RBSB-Tower-backups" ]] && ok "backup without --from refuses to guess between the two and makes nothing" \
  || bad "backup guessed ($code): $out"
echo "$out" | grep -q "test profile of $OLD" && echo "$out" | grep -q "normal profile" \
  && ok "and lists both places" || bad "places not listed: $out"
[[ "$(echo "$out" | grep -n "test profile of\|normal profile" | head -1)" == *"test profile of"* ]] \
  && ok "newest first (the old build's test profile)" || bad "order: $out"
out="$(cd "$NEW" && HOME="$OH" XDG_DATA_HOME= ./find-my-saves.sh 2>&1)"; code=$?
[[ $code == 0 ]] && echo "$out" | grep -q "$OLD/test-profile/RBSB-Tower/saves" && echo "$out" | grep -q "$OH/.local/share/RBSB-Tower/saves" \
  && ok "find-my-saves.sh lists both places" || bad "find-my-saves ($code): $out"
out="$(cd "$NEW" && HOME="$OH" XDG_DATA_HOME= ./backup-my-saves.sh --from "$OLD" 2>&1)"; code=$?
arch=("$OH"/RBSB-Tower-backups/RBSB-Tower-saves-*.tar.gz)
[[ $code == 0 && ${#arch[@]} == 1 ]] && ok "backup --from <old build folder> succeeds" || bad "backup --from ($code): $out"
if [[ ${#arch[@]} == 1 ]]; then
  R="$WORK/owner-restore"; mkdir -p "$R"; tar -xzf "${arch[0]}" -C "$R"
  [[ "$(tree_hash "$R/RBSB-Tower")" == "$old_before" ]] && ok "the backup holds the CURRENT tower (old build's test profile), byte for byte" \
    || bad "the backup is not the old build's test profile"
  grep -q "CURRENT tower" "$R/RBSB-Tower/saves/slot_1.rbsbsave" && ok "not the stale normal-profile tower" || bad "backed up the stale tower"
  grep -q "From: $OLD/test-profile/RBSB-Tower (test profile of $OLD)" "${arch[0]%.tar.gz}.MANIFEST.txt" \
    && grep -q "Restore into: $OLD/test-profile" "${arch[0]%.tar.gz}.MANIFEST.txt" \
    && ok "the manifest says where it came from and where to restore it" || bad "manifest: $(head -5 "${arch[0]%.tar.gz}.MANIFEST.txt")"
  [[ "${arch[0]}" == *test-profile-of-RBSB-Tower-0.2.0-dev-candidate-b393040* ]] && ok "the archive name says which build it came from" || bad "archive name ${arch[0]}"
fi
out="$(cd "$NEW" && HOME="$OH" XDG_DATA_HOME= ./copy-saves-to-test-profile.sh --yes 2>&1)"; code=$?
[[ $code == 1 && ! -e "$NEW/test-profile/RBSB-Tower/saves" ]] && ok "copy without --from refuses to guess and copies nothing" || bad "copy guessed ($code): $out"
out="$(cd "$NEW" && HOME="$OH" XDG_DATA_HOME= ./copy-saves-to-test-profile.sh --from "$OLD" 2>&1)"; code=$?
[[ $code == 1 && ! -e "$NEW/test-profile/RBSB-Tower/saves" ]] && echo "$out" | grep -q "test profile of $OLD" \
  && ok "copy --from shows the old build's tower and waits for confirmation" || bad "copy --from unconfirmed ($code): $out"
out="$(cd "$NEW" && HOME="$OH" XDG_DATA_HOME= ./copy-saves-to-test-profile.sh --from "$OLD" --yes 2>&1)"; code=$?
[[ $code == 0 && "$(tree_hash "$NEW/test-profile/RBSB-Tower/saves")" == "$old_saves" ]] \
  && ok "copy --from <old build folder> --yes copies the CURRENT tower exactly" || bad "copy --from --yes ($code): $out"
for form in "$OLD/test-profile" "$OLD/test-profile/RBSB-Tower" "$OLD/test-profile/RBSB-Tower/saves"; do
  N2="$WORK/new-$RANDOM"; pkg "$N2"
  out="$(cd "$N2" && HOME="$OH" XDG_DATA_HOME= ./copy-saves-to-test-profile.sh --from "$form" --yes 2>&1)"; code=$?
  [[ $code == 0 && "$(tree_hash "$N2/test-profile/RBSB-Tower/saves")" == "$old_saves" ]] \
    && ok "--from also accepts ${form#"$OLD"/}" || bad "--from $form ($code): $out"
done
out="$(cd "$NEW" && HOME="$OH" XDG_DATA_HOME= ./copy-saves-to-test-profile.sh --from "$NEW" --yes 2>&1)"; code=$?
[[ $code == 1 ]] && ok "refuses to copy a build's test profile onto itself" || bad "self copy ($code): $out"
out="$(cd "$NEW" && HOME="$OH" XDG_DATA_HOME= ./copy-saves-to-test-profile.sh --from "$WORK/no such folder" --yes 2>&1)"; code=$?
[[ $code == 1 ]] && ok "refuses a folder that does not exist" || bad "missing --from ($code): $out"
[[ "$(tree_hash "$OLD/test-profile/RBSB-Tower")" == "$old_before" ]] && ok "the old build's test profile is unchanged (every file)" || bad "OLD test profile changed"
[[ "$(tree_hash "$OH/.local/share/RBSB-Tower")" == "$normal_before" ]] && ok "the normal profile is unchanged (every file)" || bad "normal profile changed"
out="$(cd "$NEW" && HOME="$OH" XDG_DATA_HOME= ./find-my-saves.sh 2>&1)"
echo "$out" | grep -q "test profile of $NEW (THIS build)" && ok "find-my-saves.sh marks this build's own copy" || bad "THIS build not marked: $out"
# What the owner's shortcuts start (read only): a hand-made desktop launcher for the old build's
# play-test-profile.sh, and a menu entry that starts a game directly (normal profile).
mkdir -p "$OH/Desktop" "$OH/.local/share/applications"
printf '[Desktop Entry]\nType=Application\nName=RBSB Tower beta\nExec="%s/play-test-profile.sh"\n' "$OLD" > "$OH/Desktop/rbsb-beta.desktop"
printf '[Desktop Entry]\nType=Application\nName=RBSB-Tower\nExec="%s/RBSB-Tower.x86_64"\nX-RBSB-Tower-Entry=1\n' "$OLD" > "$OH/.local/share/applications/rbsb-tower.desktop"
printf '[Desktop Entry]\nType=Application\nName=Other game\nExec=/usr/games/other\n' > "$OH/Desktop/other.desktop"
# Shano's real shortcut starts the launcher through env with the NVIDIA offload variables
# (James 8062585603): the report must see through env and NAME=value words.
printf '[Desktop Entry]\nType=Application\nName=RBSB nvidia\nExec=env __NV_PRIME_RENDER_OFFLOAD=1 __GLX_VENDOR_LIBRARY_NAME=nvidia "%s/play-test-profile.sh"\n' "$OLD" > "$OH/Desktop/rbsb-nvidia.desktop"
# (unquoted is only valid for a path without spaces, so this one uses such a folder)
printf '[Desktop Entry]\nType=Application\nName=RBSB nvidia2\nExec=env __NV_PRIME_RENDER_OFFLOAD=1 %s/RBSB-Tower.x86_64\n' "$WORK/plain-old-build" > "$OH/Desktop/rbsb-nvidia2.desktop"
out="$(cd "$NEW" && HOME="$OH" XDG_DATA_HOME= ./find-my-saves.sh 2>&1)"
echo "$out" | grep -A3 "rbsb-nvidia.desktop" | grep -q "opens:  test profile of $OLD" \
  && ok "an env-prefixed shortcut is reported as opening the old build's test profile" || bad "env shortcut: $(echo "$out" | grep -A3 rbsb-nvidia.desktop)"
echo "$out" | grep -A3 "rbsb-nvidia.desktop" | grep -q "with:   __NV_PRIME_RENDER_OFFLOAD=1 __GLX_VENDOR_LIBRARY_NAME=nvidia" \
  && ok "and its NVIDIA offload settings are shown" || bad "offload not shown: $(echo "$out" | grep -A3 rbsb-nvidia.desktop)"
echo "$out" | grep -A3 "rbsb-nvidia2.desktop" | grep -q "starts: $WORK/plain-old-build/RBSB-Tower.x86_64" && echo "$out" | grep -A3 "rbsb-nvidia2.desktop" | grep -q "opens:  normal profile" \
  && ok "an unquoted env-prefixed game shortcut opens the normal profile" || bad "env2: $(echo "$out" | grep -A3 rbsb-nvidia2.desktop)"
rm "$OH/Desktop/rbsb-nvidia.desktop" "$OH/Desktop/rbsb-nvidia2.desktop"
launch_before="$(tree_hash "$OH/Desktop")$(tree_hash "$OH/.local/share/applications")"
out="$(cd "$NEW" && HOME="$OH" XDG_DATA_HOME= ./find-my-saves.sh 2>&1)"
echo "$out" | grep -A2 "rbsb-beta.desktop" | grep -q "test profile of $OLD" \
  && ok "find-my-saves.sh shows the desktop shortcut opens the old build's test profile" || bad "shortcut report: $out"
echo "$out" | grep -A2 "applications/rbsb-tower.desktop" | grep -q "normal profile" \
  && ok "and that the menu entry opens the normal profile" || bad "menu entry report: $out"
! echo "$out" | grep -q "other.desktop" && ok "other programs' shortcuts are not listed" || bad "listed another program's shortcut"
[[ "$(tree_hash "$OH/Desktop")$(tree_hash "$OH/.local/share/applications")" == "$launch_before" ]] \
  && ok "shortcuts and menu entries are only read" || bad "a shortcut changed"
# The scripts describe saves with this build's game; it must run with a throwaway data folder.
FG="$WORK/fake game"; pkg "$FG"
cat > "$FG/RBSB-Tower.x86_64" <<'GAME'
#!/usr/bin/env bash
echo "$XDG_DATA_HOME" > "$(dirname "$0")/seen-data-home"
for a in "$@"; do case "$a" in --save-info=*) f="${a#--save-info=}"; echo "$(basename "$f"): OK - Day 41 · 09:30, \$9,876,543, 77 rooms"; esac; done
GAME
chmod +x "$FG/RBSB-Tower.x86_64"
out="$(cd "$FG" && HOME="$OH" XDG_DATA_HOME= ./find-my-saves.sh 2>&1)"
echo "$out" | grep -q 'slot_1.rbsbsave: OK - Day 41 · 09:30, \$9,876,543, 77 rooms' && ok "slots are described by the game (day, time, balance, rooms)" || bad "game description missing: $out"
seen="$(cat "$FG/seen-data-home" 2>/dev/null)"
[[ -n "$seen" && "$seen" != "$OH"* && ! -e "$seen" ]] && ok "the game ran with a throwaway data folder, since removed" || bad "game ran with data home '$seen'"

echo "copy into an existing but empty or odd test-profile saves folder (James 8062585603)"
H5="$WORK/home five"; mkdir -p "$H5"; make_saves "$H5/.local/share"
src5="$(tree_hash "$H5/.local/share/RBSB-Tower/saves")"
P5="$WORK/pkg five"; pkg "$P5"; mkdir -p "$P5/test-profile/RBSB-Tower/saves"
out="$(cd "$P5" && HOME="$H5" XDG_DATA_HOME= ./copy-saves-to-test-profile.sh --yes 2>&1)"; code=$?
[[ $code == 0 && -f "$P5/test-profile/RBSB-Tower/saves/slot_1.rbsbsave" ]] && [[ "$(tree_hash "$P5/test-profile/RBSB-Tower/saves")" == "$src5" ]] \
  && ok "an empty saves folder: the files land in it, not nested one level down" || bad "empty destination ($code): $out; $(find "$P5/test-profile" | head)"
[[ -z "$(find "$P5/test-profile" -name '.copy-*')" ]] && ok "no staging folder left behind" || bad "staging folder left: $(find "$P5/test-profile" -name '.copy-*')"
P6="$WORK/pkg six"; pkg "$P6"; mkdir -p "$P6/test-profile/RBSB-Tower/saves/stray-folder"
out="$(cd "$P6" && HOME="$H5" XDG_DATA_HOME= ./copy-saves-to-test-profile.sh --yes 2>&1)"; code=$?
[[ $code == 1 && -d "$P6/test-profile/RBSB-Tower/saves/stray-folder" && ! -e "$P6/test-profile/RBSB-Tower/saves/slot_1.rbsbsave" ]] \
  && ok "a saves folder holding only folders: refuses and leaves it alone" || bad "folder-only destination ($code): $out"
P7="$WORK/pkg seven"; pkg "$P7"; mkdir -p "$P7/test-profile/RBSB-Tower"; printf 'not a folder\n' > "$P7/test-profile/RBSB-Tower/saves"
out="$(cd "$P7" && HOME="$H5" XDG_DATA_HOME= ./copy-saves-to-test-profile.sh --yes 2>&1)"; code=$?
[[ $code == 1 ]] && grep -q "not a folder" "$P7/test-profile/RBSB-Tower/saves" && ok "a file where the saves folder should be: refuses and leaves it alone" || bad "file destination ($code): $out"
[[ -z "$(find "$P6/test-profile" "$P7/test-profile" -name '.copy-*')" ]] && ok "and leaves no staging folder" || bad "staging left after refusal"
[[ "$(tree_hash "$H5/.local/share/RBSB-Tower/saves")" == "$src5" ]] && ok "the source saves are unchanged" || bad "source changed"

echo
if [[ $failures == 0 ]]; then echo "save scripts: all checks passed"; exit 0; fi
echo "save scripts: $failures check(s) FAILED"; exit 1
