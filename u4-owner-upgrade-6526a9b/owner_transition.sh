#!/usr/bin/env bash
# Rehearses the owner's exact upgrade on a packaged build, in a throwaway home with synthetic
# saves: the current tower is in the OLD b393040 build's test profile (started from a desktop
# shortcut to its play-test-profile.sh), a stale older tower sits in the normal profile.
# Usage: owner_transition.sh <package.tar.gz> <out dir>
set -uo pipefail
S=/tmp/claude-0/s/683851239547/scratchpad
PKG="$1"; OUT="$2"; rm -rf "$OUT"; mkdir -p "$OUT"
OH="$OUT/home"; mkdir -p "$OH"
log() { echo "$@" | tee -a "$OUT/transcript.txt"; }
run() { log "\$ $*"; ( cd "$PWD" && "$@" ) 2>&1 | sed "s#$OH#~#g" | tee -a "$OUT/transcript.txt"; return "${PIPESTATUS[0]}"; }
th() { (cd "$1" && find . -type f -print0 | sort -z | xargs -0 -r sha256sum | sha256sum | cut -c1-16); }
pass=0; fail=0
check() { if eval "$2"; then log "CHECK ok   $1"; pass=$((pass+1)); else log "CHECK FAIL $1"; fail=$((fail+1)); fi; }
# The old beta as the owner has it: b393040's executable, pack and launcher.
OLD="$OH/Games/RBSB-Tower-builds/RBSB-Tower-0.2.0-dev-candidate-b393040-linux-x86_64"
mkdir -p "$OLD/test-profile/RBSB-Tower/saves" "$OH/.local/share/RBSB-Tower/saves" "$OH/Desktop"
cp $S/old-b393/build/linux/RBSB-Tower.x86_64 $S/old-b393/build/linux/RBSB-Tower.pck "$OLD/"
(cd /home/user/rbsb-tower && git show b393040:tools/package/play-test-profile.sh) > "$OLD/play-test-profile.sh"; chmod +x "$OLD/play-test-profile.sh"
cp $S/owner-save/out/slot_1.rbsbsave "$OLD/test-profile/RBSB-Tower/saves/slot_1.rbsbsave"   # written by b393040 with its default rules
printf '[display]\nui_scale=1.0\n' > "$OLD/test-profile/RBSB-Tower/settings.cfg"
touch -d '2026-12-24 21:00' "$OLD/test-profile/RBSB-Tower/saves/slot_1.rbsbsave"
cp /home/user/rbsb-tower/tests/fixtures/save_schema1_v0.1.0.json "$OH/.local/share/RBSB-Tower/saves/slot_1.rbsbsave"
touch -d '2026-12-01 10:00' "$OH/.local/share/RBSB-Tower/saves/slot_1.rbsbsave"
printf '[Desktop Entry]\nType=Application\nName=RBSB Tower beta\nExec="%s/play-test-profile.sh"\nTerminal=false\n' "$OLD" > "$OH/Desktop/rbsb-tower-beta.desktop"
OLD_T="$(th "$OLD/test-profile/RBSB-Tower")"; NORM_T="$(th "$OH/.local/share/RBSB-Tower")"; DESK_T="$(th "$OH/Desktop")"
OLDBIN_T="$(sha256sum "$OLD/RBSB-Tower.x86_64" "$OLD/RBSB-Tower.pck" "$OLD/play-test-profile.sh" | sha256sum)"
export HOME="$OH"; unset XDG_DATA_HOME
N="$(basename "$PKG" .tar.gz)"; NEW="$OH/Games/RBSB-Tower-builds/$N"
tar -xzf "$PKG" -C "$OH/Games/RBSB-Tower-builds"; cd "$NEW"
log "== step 2: checksums"; run sha256sum -c --quiet SHA256SUMS.txt; check "every package checksum OK" "[[ $? == 0 ]]"
log "== step 3: find-my-saves"; run ./find-my-saves.sh > /dev/null
F="$(sed "s#$OH#~#g" < <(./find-my-saves.sh 2>&1))"
check "lists the old build's test profile first (newest)" "[[ \"\$(echo \"\$F\" | grep -m1 '^\* ')\" == *'test profile of'*b393040* ]]"
check "describes the current tower with the game (OK, Day, balance)" "echo \"\$F\" | grep -A3 'b393040-linux-x86_64/test-profile/RBSB-Tower/saves' | grep -q 'slot_1.rbsbsave: OK - Day [0-9]* · [0-9:]*, \\\$'"
check "shows the stale normal-profile tower separately" "echo \"\$F\" | grep -A3 '\.local/share/RBSB-Tower/saves' | grep -q 'format 1'"
check "shows the desktop shortcut opens the old build's test profile" "echo \"\$F\" | grep -A2 'rbsb-tower-beta.desktop' | grep -q 'opens:  test profile of'"
log "== without --from nothing is guessed"
run ./backup-my-saves.sh; c=$?; check "backup without --from refuses (exit 1) and makes nothing" "[[ $c == 1 && ! -e '$OH/RBSB-Tower-backups' ]]"
log "== step 4: backup --from OLD"
run ./backup-my-saves.sh --from "$OLD"; c=$?; check "backup --from OLD verified" "[[ $c == 0 ]]"
A="$(ls "$OH"/RBSB-Tower-backups/*.tar.gz)"; R="$OUT/restore-check"; mkdir -p "$R"; tar -xzf "$A" -C "$R"
check "the backup is the old build's test profile, byte for byte" "[[ \"\$(th '$R/RBSB-Tower')\" == '$OLD_T' ]]"
check "archive is private (600) with a matching .sha256" "[[ \$(stat -c %a '$A') == 600 ]] && (cd '$OH/RBSB-Tower-backups' && sha256sum -c --quiet \"\$(basename '$A').sha256\")"
log "== step 5: copy --from OLD (answering y at the prompt, on a terminal)"
script -qec "./copy-saves-to-test-profile.sh --from '$OLD'" /dev/null <<< "y" 2>&1 | tr -d '\r' | sed "s#$OH#~#g" | tee -a "$OUT/transcript.txt"
check "the test profile holds an exact copy of the current tower" "cmp -s '$OLD/test-profile/RBSB-Tower/saves/slot_1.rbsbsave' test-profile/RBSB-Tower/saves/slot_1.rbsbsave"
log "== this build loads the copy, builds a shaft through offices and saves (format 9)"
XDG_DATA_HOME="$OUT/harness-data" STEP=retro DIR="$NEW/test-profile/RBSB-Tower/saves" timeout 600 godot --headless --main-pack "$NEW/RBSB-Tower.pck" --script $S/owner-save/owner_step.gd 2>&1 | grep '^STEP' | tee -a "$OUT/transcript.txt" > "$OUT/new.json"
check "this build loads the copy: same day and balance find-my-saves showed" "grep -q \"\$(echo \"\$F\" | grep -m1 -o 'Day [0-9]* · [0-9:]*')\" '$OUT/new.json'"
check "built a lift through the offices and saved as format 9 with a pre-9 copy" "grep -q '\"built\":true' '$OUT/new.json' && grep -q '\"format\":9' '$OUT/new.json' && grep -q 'pre-9-1' '$OUT/new.json' && grep -q '\"saved\":true' '$OUT/new.json'"
F2="$(./find-my-saves.sh 2>&1)"
check "find-my-saves now marks THIS build's copy, with format 9" "echo \"\$F2\" | grep -A2 '(THIS build)' | grep -q 'format 9'"
log "== the old build still opens its own tower, unchanged"
XDG_DATA_HOME="$OUT/harness-data" STEP=load DIR="$OLD/test-profile/RBSB-Tower/saves" timeout 300 godot --headless --main-pack "$OLD/RBSB-Tower.pck" --script $S/owner-save/owner_step.gd 2>&1 | grep '^STEP' | tee -a "$OUT/transcript.txt" > "$OUT/old.json"
XDG_DATA_HOME="$OUT/harness-data" STEP=load DIR="$NEW/test-profile/RBSB-Tower/saves" timeout 300 godot --headless --main-pack "$OLD/RBSB-Tower.pck" --script $S/owner-save/owner_step.gd 2>&1 | grep '^STEP' | tee -a "$OUT/transcript.txt" > "$OUT/old-on-new.json"
check "old b393040 refuses this build's format 9 save, leaving it unchanged" "grep -q 'newer version' '$OUT/old-on-new.json' && grep -q '\"file_untouched\":true' '$OUT/old-on-new.json'"
check "old b393040 loads its tower (file untouched)" "grep -q '\"loaded\":true' '$OUT/old.json' && grep -q '\"file_untouched\":true' '$OUT/old.json'"
log "== packaged smoke through this build's test profile (no writes outside its folder)"
timeout 300 xvfb-run -a -s "-screen 0 1280x720x24" ./play-test-profile.sh --resolution 1280x720 -- --qa=smoke --qa-out="$OUT/smoke" 2>&1 | grep 'QA smoke' | tee -a "$OUT/transcript.txt"
check "smoke PASS" "grep -q 'QA smoke: PASS' '$OUT/transcript.txt'"
log "== switch: menu entry for this build's test profile; desktop shortcut untouched"
run ./install-desktop-entry.sh --test-profile
check "menu entry starts this build's play-test-profile.sh" "grep -q \"^Exec=\\\".*$N/play-test-profile.sh\\\"\" '$OH/.local/share/applications/rbsb-tower.desktop'"
F3="$(./find-my-saves.sh 2>&1)"
check "find-my-saves reports the menu entry opens THIS build's test profile" "echo \"\$F3\" | grep -A2 'applications/rbsb-tower.desktop' | grep -q 'test profile of .*$N'"
log "== switch back"
run ./install-desktop-entry.sh --remove
check "menu entry removed" "[[ ! -e '$OH/.local/share/applications/rbsb-tower.desktop' ]]"
log "== nothing of the owner's was changed"
check "old build's test profile unchanged (every file)" "[[ \"\$(th '$OLD/test-profile/RBSB-Tower')\" == '$OLD_T' ]]"
check "old build's executable, pack and launcher unchanged" "[[ \"\$(sha256sum '$OLD/RBSB-Tower.x86_64' '$OLD/RBSB-Tower.pck' '$OLD/play-test-profile.sh' | sha256sum)\" == '$OLDBIN_T' ]]"
check "normal profile unchanged (every file)" "[[ \"\$(th '$OH/.local/share/RBSB-Tower')\" == '$NORM_T' ]]"
check "desktop shortcut unchanged" "[[ \"\$(th '$OH/Desktop')\" == '$DESK_T' ]]"
log "== documented full restore into the old build's test profile"
mv "$OLD/test-profile/RBSB-Tower" "$OLD/test-profile/RBSB-Tower.before-restore"
tar -xzf "$A" -C "$OLD/test-profile"
check "restore gives back the old build's test profile byte for byte" "[[ \"\$(th '$OLD/test-profile/RBSB-Tower')\" == '$OLD_T' ]]"
grep -q "Restore into: $OLD/test-profile" "${A%.tar.gz}.MANIFEST.txt"; check "the MANIFEST names that folder" "[[ $? == 0 ]]"
log "RESULT: $pass ok, $fail failed"
