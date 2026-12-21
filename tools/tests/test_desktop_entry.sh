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

echo
if [[ $failures -eq 0 ]]; then echo "DESKTOP ENTRY TEST PASS"; else echo "DESKTOP ENTRY TEST FAIL ($failures)"; exit 1; fi
