#!/usr/bin/env bash
# Regression test for tools/package/install-desktop-entry.sh in a throwaway home folder.
# Checks the entry for ordinary and awkward folder names (spaces, $, quotes, backslash, %),
# validates it with desktop-file-validate when installed, decodes Exec back to the executable
# path as the Desktop Entry Specification says, and checks --remove and the refusals.
# Usage: tools/tests/test_desktop_entry.sh      Exit 0 = all checks passed.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
SCRIPT="$ROOT/tools/package/install-desktop-entry.sh"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
failures=0
ok() { echo "  ok   $1"; }
bad() { echo "  FAIL $1"; failures=$((failures + 1)); }

# Decodes the Exec key: string unescape (\\ -> \), then split quoted arguments, unescaping
# \" \` \$ \\ inside quotes, and %% -> %.
decode_exec() {
  python3 - "$1" <<'PY'
import sys
line = open(sys.argv[1]).read().split("\nExec=", 1)[1].split("\n", 1)[0]
s = line.replace("\\\\", "\x00").replace("\x00", "\\")  # string-level unescape of \\ only
args, cur, i, q = [], "", 0, False
while i < len(s):
    c = s[i]
    if q:
        if c == "\\" and i + 1 < len(s) and s[i + 1] in '"`$\\':
            cur += s[i + 1]; i += 2; continue
        if c == '"':
            q = False; i += 1; continue
        cur += c
    elif c == '"':
        q = True
    elif c == " ":
        if cur: args.append(cur); cur = ""
    else:
        cur += c
    i += 1
if cur: args.append(cur)
print("\n".join(a.replace("%%", "%") for a in args))
PY
}

make_game() { # make_game <dir>
  mkdir -p "$1"
  cp "$SCRIPT" "$1/install-desktop-entry.sh"
  printf '#!/bin/sh\n' > "$1/play-test-profile.sh"; chmod +x "$1/play-test-profile.sh"
  printf '#!/bin/sh\n' > "$1/RBSB-Tower.x86_64"
  : > "$1/RBSB-Tower.pck"
  cp "$ROOT/packaging/rbsb-tower.svg" "$1/rbsb-tower.svg"
}

for name in "RBSB-Tower" "My Games/RBSB Tower 0.2" 'odd $HOME "quoted" back\slash 100%'; do
  echo "== folder: $name"
  export HOME="$WORK/home" XDG_DATA_HOME="$WORK/home/.local/share"
  rm -rf "$HOME"; mkdir -p "$HOME"
  game="$WORK/games/$name"
  make_game "$game"
  out=$("$game/install-desktop-entry.sh" 2>&1) && ok "installs" || bad "installs: $out"
  entry="$XDG_DATA_HOME/applications/rbsb-tower.desktop"
  [[ -f "$entry" ]] && ok "entry written" || { bad "entry written"; continue; }
  [[ -f "$XDG_DATA_HOME/icons/hicolor/scalable/apps/rbsb-tower.svg" ]] && ok "icon installed" || bad "icon installed"
  if command -v desktop-file-validate >/dev/null 2>&1; then
    v=$(desktop-file-validate "$entry" 2>&1) && ok "desktop-file-validate passes" || bad "desktop-file-validate: $v"
  else
    echo "  skip desktop-file-validate (not installed)"
  fi
  real="$(cd "$game" && pwd -P)/RBSB-Tower.x86_64"
  decoded="$(decode_exec "$entry")"
  [[ "$decoded" == "$real" ]] && ok "Exec decodes to the executable" || bad "Exec decodes to [$decoded], want [$real]"
  grep -q "^Comment=.*Created By Shane BlackbuRn$" "$entry" && ok "credit in the entry" || bad "credit in the entry"
  out=$("$game/install-desktop-entry.sh" 2>&1) && ok "re-running updates in place" || bad "re-run: $out"
  [[ $(ls -A "$XDG_DATA_HOME/applications" | grep -c rbsb) == 1 ]] && ok "no stray temporary files" || bad "stray files: $(ls -A "$XDG_DATA_HOME/applications")"
  out=$("$game/install-desktop-entry.sh" --remove 2>&1) && ok "--remove succeeds" || bad "--remove: $out"
  [[ ! -e "$entry" && ! -e "$XDG_DATA_HOME/icons/hicolor/scalable/apps/rbsb-tower.svg" ]] && ok "entry and icon removed" || bad "entry or icon left behind"
  [[ -f "$game/RBSB-Tower.x86_64" ]] && ok "the game folder is untouched" || bad "game folder changed"
done

echo "== refusals"
export HOME="$WORK/home2" XDG_DATA_HOME="$WORK/home2/.local/share"
mkdir -p "$XDG_DATA_HOME/applications"
printf '[Desktop Entry]\nType=Application\nName=Something else\nExec=true\n' > "$XDG_DATA_HOME/applications/rbsb-tower.desktop"
make_game "$WORK/g2"
"$WORK/g2/install-desktop-entry.sh" >/dev/null 2>&1 && bad "overwrote a foreign entry" || ok "refuses to overwrite an entry it did not create"
"$WORK/g2/install-desktop-entry.sh" --remove >/dev/null 2>&1 && bad "removed a foreign entry" || ok "refuses to remove an entry it did not create"
grep -q "Something else" "$XDG_DATA_HOME/applications/rbsb-tower.desktop" && ok "foreign entry intact" || bad "foreign entry changed"
rm -f "$XDG_DATA_HOME/applications/rbsb-tower.desktop"
mkdir -p "$WORK/g3"; cp "$SCRIPT" "$WORK/g3/"
"$WORK/g3/install-desktop-entry.sh" >/dev/null 2>&1 && bad "installed without the game" || ok "refuses when the game is not in the folder"
[[ ! -e "$XDG_DATA_HOME/applications/rbsb-tower.desktop" ]] && ok "nothing written on refusal" || bad "wrote an entry on refusal"
out=$("$WORK/g3/install-desktop-entry.sh" --remove 2>&1) && ok "--remove with nothing installed is fine" || bad "--remove nothing: $out"

# --test-profile: the entry starts ./play-test-profile.sh, so the menu opens the same tower as a
# shortcut to that script (the owner plays the beta from its test profile; James 8061732211).
for name in "RBSB-Tower" 'odd $HOME "quoted" back\slash 100%'; do
  echo "== --test-profile, folder: $name"
  export HOME="$WORK/home" XDG_DATA_HOME="$WORK/home/.local/share"
  rm -rf "$HOME"; mkdir -p "$HOME"
  game="$WORK/tp/$name"; make_game "$game"
  entry="$XDG_DATA_HOME/applications/rbsb-tower.desktop"
  out=$("$game/install-desktop-entry.sh" --test-profile 2>&1) && ok "installs with --test-profile" || bad "--test-profile: $out"
  [[ "$(decode_exec "$entry")" == "$(cd "$game" && pwd -P)/play-test-profile.sh" ]] \
    && ok "Exec runs this folder's play-test-profile.sh" || bad "Exec decodes to: $(decode_exec "$entry")"
  grep -qx "Name=RBSB-Tower (test profile)" "$entry" && ok "the menu name says test profile" || bad "name: $(grep ^Name= "$entry")"
  echo "$out" | grep -q "test-profile" && ok "says which saves it will open" || bad "no profile message: $out"
  if command -v desktop-file-validate >/dev/null; then
    desktop-file-validate "$entry" && ok "desktop-file-validate passes" || bad "desktop-file-validate"
  fi
  out=$("$game/install-desktop-entry.sh" 2>&1)
  [[ "$(decode_exec "$entry")" == "$(cd "$game" && pwd -P)/RBSB-Tower.x86_64" ]] && echo "$out" | grep -q "normal profile" \
    && ok "without the option it goes back to the game itself and says it opens the normal profile" || bad "plain re-run: $out"
done
rm "$WORK/tp/RBSB-Tower/play-test-profile.sh"
out=$("$WORK/tp/RBSB-Tower/install-desktop-entry.sh" --test-profile 2>&1) && bad "--test-profile without the launcher" || ok "--test-profile refuses when play-test-profile.sh is missing"
out=$("$WORK/tp/RBSB-Tower/install-desktop-entry.sh" --bogus 2>&1) && bad "accepted --bogus" || ok "unknown option refused"

# --nvidia-offload keeps the owner's NVIDIA PRIME choice in the entry (James 8062585603).
echo "== --test-profile --nvidia-offload"
export HOME="$WORK/home" XDG_DATA_HOME="$WORK/home/.local/share"; rm -rf "$HOME"; mkdir -p "$HOME"
game="$WORK/nv/RBSB Tower"; make_game "$game"; entry="$XDG_DATA_HOME/applications/rbsb-tower.desktop"
out=$("$game/install-desktop-entry.sh" --test-profile --nvidia-offload 2>&1) && ok "installs with both options" || bad "both options: $out"
[[ "$(decode_exec "$entry" | tr '\n' '|')" == "env|__NV_PRIME_RENDER_OFFLOAD=1|__GLX_VENDOR_LIBRARY_NAME=nvidia|$(cd "$game" && pwd -P)/play-test-profile.sh|" ]] \
  && ok "Exec is env with the two offload variables, then play-test-profile.sh" || bad "Exec: $(decode_exec "$entry" | tr '\n' '|')"
if command -v desktop-file-validate >/dev/null; then desktop-file-validate "$entry" && ok "validates" || bad "validate"; fi
out=$("$game/install-desktop-entry.sh" --nvidia-offload --test-profile 2>&1) && ok "options in either order" || bad "order: $out"
out=$("$game/install-desktop-entry.sh" --nvidia-offload 2>&1)
[[ "$(decode_exec "$entry" | tr '\n' '|')" == "env|__NV_PRIME_RENDER_OFFLOAD=1|__GLX_VENDOR_LIBRARY_NAME=nvidia|$(cd "$game" && pwd -P)/RBSB-Tower.x86_64|" ]] \
  && ok "--nvidia-offload alone wraps the game itself" || bad "offload alone: $(decode_exec "$entry" | tr '\n' '|')"
out=$("$game/install-desktop-entry.sh" --remove --test-profile 2>&1) && bad "accepted --remove with another option" || ok "--remove takes no other option"

echo
if [[ $failures -eq 0 ]]; then echo "DESKTOP ENTRY TEST PASS"; else echo "DESKTOP ENTRY TEST FAIL ($failures)"; exit 1; fi
