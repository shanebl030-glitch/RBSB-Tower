#!/usr/bin/env bash
# PKG1 package lifecycle test (SAFE-UPDATES-DESIGN section 23.6). Created By Shane BlackbuRn
#
# Installs, upgrades, downgrades, removes, purges and reinstalls the rbsb-tower-beta package on a
# THROWAWAY system (a CI container), as root, and checks after every step that:
#   - the package system reports the expected state and version;
#   - a normal user's saves and settings in ~/.local/share/RBSB-Tower-Beta are byte-identical;
#   - the INSTALLED game loads that user's named tower through its own Load path and finds
#     each named person (QA scenario pkg-find), and reports package mode and the beta data folder.
# Also: the launcher refuses root; a truncated package is refused with nothing changed; an
# unpacked-but-unconfigured package (an interrupted dpkg run) is recovered by dpkg --configure -a.
# PKG2: the installed game imports a tower from a standalone beta's profile through its own menu,
# leaving that profile unchanged.
# Only synthetic saves (tools/make_named_save.gd) are used.
#
# Usage: RBSB_DEB_TEST_DISPOSABLE=1 tools/tests/test_deb_lifecycle.sh OLD.deb NEW.deb SAVE.rbsbsave
set -uo pipefail
[[ "${RBSB_DEB_TEST_DISPOSABLE:-}" == 1 ]] || { echo "refusing: this test installs packages system-wide; run it only on a throwaway system with RBSB_DEB_TEST_DISPOSABLE=1" >&2; exit 2; }
[[ "$(id -u)" == 0 ]] || { echo "refusing: needs root (a throwaway container)" >&2; exit 2; }
[[ $# -eq 3 ]] || { echo "usage: $0 OLD.deb NEW.deb SAVE.rbsbsave" >&2; exit 2; }
OLD="$(readlink -f "$1")"; NEW="$(readlink -f "$2")"; SAVE="$(readlink -f "$3")"
for f in "$OLD" "$NEW" "$SAVE"; do test -s "$f" || { echo "missing $f" >&2; exit 2; }; done
export DEBIAN_FRONTEND=noninteractive
PKG=rbsb-tower-beta
U=rbsbtester
FAIL=0
pass() { echo "  PASS $*"; }
fail() { echo "  FAIL $*"; FAIL=1; }
check() { local what="$1"; shift; if "$@" >/dev/null 2>&1; then pass "$what"; else fail "$what"; fi; }
ver() { dpkg-query -W -f='${Version}' "$PKG" 2>/dev/null; }
status() { dpkg-query -W -f='${db:Status-Abbrev}' "$PKG" 2>/dev/null | tr -d ' '; }
debver() { dpkg-deb -f "$1" Version; }

id "$U" >/dev/null 2>&1 || useradd -m -s /bin/bash "$U"
H="$(getent passwd "$U" | cut -d: -f6)"
DATA="$H/.local/share/RBSB-Tower-Beta"
OUT="$(mktemp -d)"; chmod 0777 "$OUT"
as_user() { runuser -u "$U" -- env -u XDG_DATA_HOME HOME="$H" "$@"; }
manifest() { (cd "$DATA" && find saves -type f -print0 | LC_ALL=C sort -z | xargs -0 sha256sum; test -f settings.cfg && sha256sum settings.cfg) 2>/dev/null; }

find_check() { # find_check <label>
  local tag="t$RANDOM"
  as_user timeout 180 /usr/games/rbsb-tower-beta --headless -- --qa=pkg-find --qa-source="$DATA/saves/slot_1.rbsbsave" \
    --qa-find=Ross,Sam,Michele --qa-out="$OUT" --qa-tag="$tag" > "$OUT/$tag.log" 2>&1
  local j="$OUT/qa-pkg-find-$tag.json"
  if grep -q "QA pkg-find: PASS" "$OUT/$tag.log" && grep -q '"install_mode": "package"' "$j" \
      && grep -q "\"data_dir\": \"$DATA\"" "$j"; then
    pass "$1: the installed game loads the tower and finds Ross, Sam and Michele (package mode, beta data folder)"
  else
    fail "$1: pkg-find"; sed 's/^/      /' "$OUT/$tag.log" | tail -15; test -f "$j" && sed 's/^/      /' "$j"
  fi
}
data_same() { # data_same <label>
  if [[ "$(manifest)" == "$BASE" ]]; then pass "$1: saves and settings byte-identical"; else fail "$1: saves or settings changed"; diff <(echo "$BASE") <(manifest) | head; fi
}

echo "== install $(debver "$OLD")"
apt-get update -qq >/dev/null 2>&1 || true
check "apt installs the package with its dependencies" apt-get install -y -qq "$OLD"
check "installed version is $(debver "$OLD")" test "$(ver)" = "$(debver "$OLD")"
check "launch command, menu entry and icon are installed" test -x /usr/games/rbsb-tower-beta -a -f /usr/share/applications/$PKG.desktop -a -f /usr/share/icons/hicolor/scalable/apps/$PKG.svg
check "the game and its override.cfg are in /opt/rbsb-tower-beta" test -x /opt/rbsb-tower-beta/RBSB-Tower.x86_64 -a -f /opt/rbsb-tower-beta/override.cfg
if command -v desktop-file-validate >/dev/null 2>&1 || apt-get install -y -qq desktop-file-utils >/dev/null 2>&1; then
  check "the installed menu entry validates" desktop-file-validate /usr/share/applications/$PKG.desktop
fi
check "nothing the package owns is in a home folder" bash -c "! dpkg -L $PKG | grep -qE '^/(home|root)(/|$)'"
check "no maintainer scripts" bash -c "! ls /var/lib/dpkg/info/$PKG.{preinst,postinst,prerm,postrm} 2>/dev/null | grep -q ."
check "the launcher refuses to start the game as root" bash -c "! /usr/games/rbsb-tower-beta --headless -- --system-report"
as_user timeout 120 /usr/games/rbsb-tower-beta --headless -- --system-report > "$OUT/report.txt" 2>&1
check "system report: beta package install" grep -q "^Install: Beta package (installed in /opt/rbsb-tower-beta)" "$OUT/report.txt"
check "system report: data folder is the beta folder (home shown as ~)" grep -q "^Data folder: ~/.local/share/RBSB-Tower-Beta$" "$OUT/report.txt"
check "system report: no home folder path" bash -c "! grep -qF '$H' '$OUT/report.txt'"
check "the first start created the beta data folder, owned by the user" test "$(stat -c %U "$DATA")" = "$U"
check "the normal RBSB-Tower folder was not created" test ! -e "$H/.local/share/RBSB-Tower"

as_user mkdir -p "$DATA/saves"
install -o "$U" -g "$U" -m 0644 "$SAVE" "$DATA/saves/slot_1.rbsbsave"
printf '[display]\nshow_fps=true\n' > "$DATA/settings.cfg"; chown "$U:$U" "$DATA/settings.cfg"
BASE="$(manifest)"
find_check "after install"
data_same "after the game ran"

echo "== PKG2: import from a standalone beta's profile through the installed game's menu"
# A synthetic standalone profile in the user's ~/.local/share/RBSB-Tower (where the standalone
# betas keep their data). The installed game finds it beside its own folder, imports slot 1 into
# its QA run's isolated folder through the real dialog, loads it and finds the names. The source
# must be byte-identical afterwards (contents, mode and time) and the beta saves untouched.
SRC="$H/.local/share/RBSB-Tower"
install -d -o "$U" -g "$U" "$SRC" "$SRC/saves"
install -o "$U" -g "$U" -m 0644 "$SAVE" "$SRC/saves/slot_1.rbsbsave"
src_state() { (cd "$SRC" && find . -printf '%p %y %m %T@ %s\n' | LC_ALL=C sort; find . -type f -print0 | LC_ALL=C sort -z | xargs -0 sha256sum); }
SRC_BEFORE="$(src_state)"
tag="i$RANDOM"
as_user timeout 180 /usr/games/rbsb-tower-beta --headless -- --qa=pkg-import --qa-find=Ross,Sam,Michele \
  --qa-out="$OUT" --qa-tag="$tag" > "$OUT/$tag.log" 2>&1
j="$OUT/qa-pkg-import-$tag.json"
if mv --help 2>/dev/null | grep -q -- '--no-copy'; then
  if grep -q "QA pkg-import: PASS" "$OUT/$tag.log" && grep -q '"source": "~/.local/share/RBSB-Tower"' "$j"; then
    pass "the installed game imports the standalone tower through its menu and finds Ross, Sam and Michele"
  else
    fail "pkg-import"; sed 's/^/      /' "$OUT/$tag.log" | tail -15; test -f "$j" && sed 's/^/      /' "$j"
  fi
else
  # coreutils < 9.4 (Ubuntu 22.04 / Mint 21): the backup's no-replace rename is unavailable, so
  # the import must refuse before copying anything (fail closed).
  if grep -q "No backup of this game" "$j" && ! grep -q '"result": "complete"' "$j"; then
    pass "old coreutils (no mv --no-copy): the import refuses before copying, with the reason shown"
  else
    fail "pkg-import on old coreutils did not refuse cleanly"; sed 's/^/      /' "$OUT/$tag.log" | tail -15; test -f "$j" && sed 's/^/      /' "$j"
  fi
fi
check "the standalone profile is unchanged (contents, modes and times)" test "$(src_state)" = "$SRC_BEFORE"
data_same "after the import (it went into the QA run's own folder)"

echo "== upgrade to $(debver "$NEW")"
check "apt upgrades to the newer package" apt-get install -y -qq "$NEW"
check "installed version is $(debver "$NEW")" test "$(ver)" = "$(debver "$NEW")"
data_same "after upgrade"
find_check "after upgrade"

echo "== downgrade"
apt-get install -y -qq "$OLD" >/dev/null 2>&1
check "an older package is not installed without --allow-downgrades" test "$(ver)" = "$(debver "$NEW")"
check "with --allow-downgrades the older package installs" apt-get install -y -qq --allow-downgrades "$OLD"
check "installed version is $(debver "$OLD")" test "$(ver)" = "$(debver "$OLD")"
data_same "after downgrade"
check "upgrade again" apt-get install -y -qq "$NEW"

echo "== damaged package"
head -c 200000 "$NEW" > "$OUT/truncated.deb"
check "a truncated package is refused" bash -c "! dpkg -i '$OUT/truncated.deb'"
check "the installed version is unchanged" test "$(ver)" = "$(debver "$NEW")"
check "and the package is still fully installed" test "$(status)" = "ii"
find_check "after the refused package"

echo "== interrupted dpkg run (unpacked, not configured)"
check "dpkg --unpack leaves the package unconfigured" bash -c "dpkg --unpack '$OLD' >/dev/null 2>&1 && test \"\$(dpkg-query -W -f='\${db:Status-Abbrev}' $PKG | tr -d ' ')\" = iU"
check "dpkg --configure -a recovers it" bash -c "dpkg --configure -a >/dev/null 2>&1 && test \"\$(dpkg-query -W -f='\${db:Status-Abbrev}' $PKG | tr -d ' ')\" = ii"
data_same "after the interrupted run"
check "upgrade again" apt-get install -y -qq "$NEW"

echo "== remove, reinstall, purge, reinstall"
check "apt removes the package" apt-get remove -y -qq "$PKG"
check "the game, launcher and menu entry are gone" test ! -e /opt/rbsb-tower-beta -a ! -e /usr/games/rbsb-tower-beta -a ! -e /usr/share/applications/$PKG.desktop
data_same "after remove"
check "reinstall" apt-get install -y -qq "$NEW"
find_check "after reinstall"
check "apt purges the package" apt-get purge -y -qq "$PKG"
check "nothing of the package is left in dpkg" bash -c "! dpkg-query -W $PKG >/dev/null 2>&1 || test \"\$(dpkg-query -W -f='\${db:Status-Abbrev}' $PKG | tr -d ' ')\" = un"
data_same "after purge"
check "reinstall after purge" apt-get install -y -qq "$NEW"
find_check "after purge and reinstall"
data_same "at the end"

rm -rf "$OUT"
if [[ $FAIL -eq 0 ]]; then echo "DEB LIFECYCLE: PASS"; else echo "DEB LIFECYCLE: FAIL"; fi
exit $FAIL
