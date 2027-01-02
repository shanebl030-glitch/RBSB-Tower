#!/usr/bin/env bash
# Builds the rbsb-tower-beta Debian package (PKG1, SAFE-UPDATES-DESIGN section 23.2) from the
# exported game in build/linux (run tools/build.sh first). Created By Shane BlackbuRn
#
# Usage: tools/deb.sh --beta N [--private-atlases] [--trust-key PUBLIC.pem]
#   --beta N            the beta number, 1-9999: the package version is <game version>~beta<N>,
#                       so dpkg/apt always order upgrades correctly; N never goes down.
#   --private-atlases   PRIVATE BETAS ONLY: also install the git-ignored people and founder sprite
#                       sets (private_assets/people, private_assets/founder) beside the game. The
#                       file is then named *.PRIVATE.deb and must never be attached to public GitHub,
#                       evidence branches or CI artefacts (decisions 8131443412, 8135797501).
#   --trust-key PEM     PKG3: the release public key the installed game and its install helper trust
#                       for later updates (written to /opt/rbsb-tower-beta/trust/trust.json). Public
#                       keys only. Without it, the game's Install from file says the build has no
#                       release key and stays disabled. CI uses a throwaway TEST key.
# Output: dist/deb/rbsb-tower-beta_<version>_amd64[.PRIVATE].deb, its .sha256, and
#         dist/deb/PACKAGE-INFO.txt (version, build commit, private atlases yes/no, file list).
#
# The package installs only into /opt/rbsb-tower-beta, /usr/games/rbsb-tower-beta,
# /usr/share/applications, /usr/share/icons/hicolor, /usr/share/man, /usr/share/doc, and (PKG3) the
# install helper /usr/libexec/rbsb-tower-beta/install-update with its polkit action in
# /usr/share/polkit-1/actions. It has NO maintainer
# scripts: menu and icon caches are refreshed by dpkg's own triggers, so installing, upgrading,
# removing or purging it can never touch anyone's home folder or saves.
# Reproducible: fixed ownership (root), fixed timestamps (the commit time) and fixed file order.
set -euo pipefail
cd "$(dirname "$0")/.."

BETA=""
PRIVATE=false
TRUST_KEY=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    --beta) BETA="${2:-}"; shift 2 ;;
    --private-atlases) PRIVATE=true; shift ;;
    --trust-key) TRUST_KEY="${2:-}"; shift 2 ;;
    *) echo "usage: tools/deb.sh --beta N [--private-atlases] [--trust-key PUBLIC.pem]" >&2; exit 2 ;;
  esac
done
[[ "$BETA" =~ ^[1-9][0-9]{0,3}$ ]] || { echo "error: --beta must be a number from 1 to 9999" >&2; exit 2; }
if [[ -n "$TRUST_KEY" ]]; then
  test -s "$TRUST_KEY" || { echo "error: --trust-key $TRUST_KEY not found" >&2; exit 2; }
  ! grep -q "PRIVATE KEY" "$TRUST_KEY" || { echo "error: --trust-key must be a PUBLIC key" >&2; exit 2; }
fi

PKG=rbsb-tower-beta
OPT=/opt/rbsb-tower-beta
GAMEVER="$(sed -n 's/^config\/version="\(.*\)"/\1/p' project.godot)"
UPSTREAM="${GAMEVER%%-*}"
[[ "$UPSTREAM" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "error: cannot read the game version ($GAMEVER)" >&2; exit 1; }
VERSION="${UPSTREAM}~beta${BETA}"
COMMIT="$(git rev-parse --short=12 HEAD 2>/dev/null || echo unknown)"
EPOCH="$(git log -1 --format=%ct 2>/dev/null || date -u +%s)"
export SOURCE_DATE_EPOCH="$EPOCH"
for f in build/linux/RBSB-Tower.x86_64 build/linux/RBSB-Tower.pck; do
  test -s "$f" || { echo "error: missing $f - run tools/build.sh first" >&2; exit 1; }
done
if $PRIVATE; then
  for d in private_assets/people private_assets/founder; do
    test -d "$d" || { echo "error: --private-atlases needs $d" >&2; exit 1; }
  done
fi

OUT=dist/deb
ROOT="$(mktemp -d)"
trap 'rm -rf "$ROOT"' EXIT
umask 022
chmod 0755 "$ROOT"
install -d "$ROOT/DEBIAN" "$ROOT$OPT" "$ROOT/usr/games" "$ROOT/usr/share/applications" \
  "$ROOT/usr/share/icons/hicolor/scalable/apps" "$ROOT/usr/share/doc/$PKG" "$ROOT/usr/share/man/man6" \
  "$ROOT/usr/share/lintian/overrides" "$ROOT/usr/libexec/$PKG" "$ROOT/usr/share/polkit-1/actions"
install -m 0755 build/linux/RBSB-Tower.x86_64 "$ROOT$OPT/RBSB-Tower.x86_64"
install -m 0644 build/linux/RBSB-Tower.pck "$ROOT$OPT/RBSB-Tower.pck"
install -m 0644 packaging/deb/override.cfg "$ROOT$OPT/override.cfg"
install -m 0755 packaging/deb/rbsb-tower-beta "$ROOT/usr/games/rbsb-tower-beta"
install -m 0755 packaging/deb/install-update "$ROOT/usr/libexec/$PKG/install-update"
install -m 0644 packaging/deb/org.rbsb.tower-beta.install-update.policy \
  "$ROOT/usr/share/polkit-1/actions/org.rbsb.tower-beta.install-update.policy"
gzip -9n < packaging/deb/rbsb-tower-beta.6 > "$ROOT/usr/share/man/man6/rbsb-tower-beta.6.gz"
chmod 0644 "$ROOT/usr/share/man/man6/rbsb-tower-beta.6.gz"
install -m 0644 packaging/deb/lintian-overrides "$ROOT/usr/share/lintian/overrides/$PKG"
install -m 0644 packaging/deb/rbsb-tower-beta.desktop "$ROOT/usr/share/applications/rbsb-tower-beta.desktop"
install -m 0644 packaging/rbsb-tower.svg "$ROOT/usr/share/icons/hicolor/scalable/apps/rbsb-tower-beta.svg"
if $PRIVATE; then
  cp -r private_assets/people "$ROOT$OPT/people_atlas"
  cp -r private_assets/founder "$ROOT$OPT/founder_atlas"
  find "$ROOT$OPT/people_atlas" "$ROOT$OPT/founder_atlas" -type d -exec chmod 0755 {} + -o -type f -exec chmod 0644 {} +
fi

# Notices and the engine's own listing of the pack (made from an empty folder).
GODOT_BIN="${GODOT:-godot}"
TRUST_ID="none (Install from file is disabled in this build)"
if [[ -n "$TRUST_KEY" ]]; then
  install -d -m 0755 "$ROOT$OPT/trust"
  "$GODOT_BIN" --headless --path . --script res://tools/package/trust_file.gd -- "$(realpath "$TRUST_KEY")" "$ROOT$OPT/trust/trust.json" >/dev/null 2>&1
  test -s "$ROOT$OPT/trust/trust.json" || { echo "error: could not write the trusted keys file" >&2; exit 1; }
  chmod 0644 "$ROOT$OPT/trust/trust.json"
  TRUST_ID="$(sed -n 's/.*"key_id":"\([0-9a-f]\{64\}\)".*/\1/p' "$ROOT$OPT/trust/trust.json")"
fi
DOC="$ROOT/usr/share/doc/$PKG"
"$GODOT_BIN" --headless --script tools/package/notices.gd -- "$DOC/THIRD-PARTY-NOTICES.txt" >/dev/null 2>&1
test -s "$DOC/THIRD-PARTY-NOTICES.txt" || { echo "error: could not write THIRD-PARTY-NOTICES.txt" >&2; exit 1; }
empty="$(mktemp -d)"
(cd "$empty" && "$GODOT_BIN" --headless --script "$OLDPWD/tools/package/pck_contents.gd" -- "$OLDPWD/build/linux/RBSB-Tower.pck" "$DOC/PCK-CONTENTS.txt" >/dev/null 2>&1)
rmdir "$empty"
grep -q "^# sha256 " "$DOC/PCK-CONTENTS.txt" || { echo "error: could not list the pack contents" >&2; exit 1; }
cat > "$DOC/copyright" <<COPY
Format: https://www.debian.org/doc/packaging-manuals/copyright-format/1.0/
Upstream-Name: RBSB-Tower
Source: https://github.com/shanebl030-glitch/RBSB-Tower

Files: *
Copyright: 2026 Shane BlackbuRn
License: other
 RBSB-Tower is an original game by Shane BlackbuRn. This package is a private
 beta supplied for testing; it is not a public release and carries no licence
 to redistribute it. Created By Shane BlackbuRn
 .
 Third-party components (the Godot Engine and what it bundles, and any other
 credited material) keep their own licences: see
 /usr/share/doc/rbsb-tower-beta/THIRD-PARTY-NOTICES.txt.
COPY
# A changelog entry for this package version (a native package: changelog.gz).
DATE="$(date -u -d "@$EPOCH" -R)"
printf '%s (%s) unstable; urgency=low\n\n  * Private beta %s, game build %s. See the game'"'"'s CHANGELOG.md.\n\n -- Shane BlackbuRn <shanebl030-glitch@users.noreply.github.com>  %s\n' \
  "$PKG" "$VERSION" "$BETA" "$COMMIT" "$DATE" | gzip -9n > "$DOC/changelog.gz"
cp CHANGELOG.md "$DOC/CHANGELOG.md"

SIZE="$(du -sk --apparent-size --exclude=DEBIAN "$ROOT" | cut -f1)"
ATLASES="not included (Classic people only)"
$PRIVATE && ATLASES="INCLUDED (private: never publish)"
cat > "$ROOT/DEBIAN/control" <<CTRL
Package: $PKG
Version: $VERSION
Architecture: amd64
Maintainer: Shane BlackbuRn <shanebl030-glitch@users.noreply.github.com>
Installed-Size: $SIZE
Depends: libc6 (>= 2.28), libgl1, libx11-6, libxcursor1, libxext6, libxi6, libxinerama1, libxrandr2, libxrender1, libfontconfig1, pkexec | policykit-1, openssl, python3
Recommends: libasound2 | libasound2t64, libpulse0, libxkbcommon0, libdbus-1-3, libudev1
Section: games
Priority: optional
Homepage: https://github.com/shanebl030-glitch/RBSB-Tower
Description: RBSB-Tower private beta - tower construction game
 An original 2D tower construction and management game (private beta channel,
 not a release). Start it from the menu (RBSB-Tower (Beta)) or with
 /usr/games/rbsb-tower-beta.
 .
 Saves and settings are kept for each user in ~/.local/share/RBSB-Tower-Beta.
 Installing, upgrading, removing or purging this package never touches them.
 .
 Game build $COMMIT. Created By Shane BlackbuRn
CTRL
( cd "$ROOT" && find . -path ./DEBIAN -prune -o -type f -printf '%P\0' | LC_ALL=C sort -z | xargs -0 md5sum ) > "$ROOT/DEBIAN/md5sums"
chmod 0644 "$ROOT/DEBIAN/control" "$ROOT/DEBIAN/md5sums"
find "$ROOT" -exec touch -h -d "@$EPOCH" {} +

mkdir -p "$OUT"
NAME="${PKG}_${VERSION}_amd64"
$PRIVATE && NAME="$NAME.PRIVATE"
DEB="$OUT/$NAME.deb"
rm -f "$DEB" "$DEB.sha256"
dpkg-deb --root-owner-group -Zxz --build "$ROOT" "$DEB" >/dev/null
(cd "$OUT" && sha256sum "$NAME.deb" > "$NAME.deb.sha256")
{
  echo "rbsb-tower-beta package - Created By Shane BlackbuRn"
  echo "File: $NAME.deb"
  echo "Version: $VERSION (beta $BETA)"
  echo "Game build: $COMMIT"
  echo "Private people sprites: $ATLASES"
  echo "Trusted release key: $TRUST_ID"
  echo "SHA-256: $(cut -d' ' -f1 "$OUT/$NAME.deb.sha256")"
  echo
  dpkg-deb --contents "$DEB" | awk '{print $1, $6}'
} > "$OUT/PACKAGE-INFO.txt"
echo "Built $DEB"
echo "Private people sprites: $ATLASES"
