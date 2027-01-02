#!/usr/bin/env bash
# PKG3 install helper test (SAFE-UPDATES-DESIGN section 23.7f). Created By Shane BlackbuRn
#
# On a THROWAWAY system (a CI container), as root: installs beta OLD (which trusts a TEST key),
# then runs the installed helper /usr/libexec/rbsb-tower-beta/install-update directly (the role
# pkexec plays on a desktop, with PKEXEC_UID set as pkexec sets it) against tampered inputs, each
# of which must be refused with the installed version, the user's saves and the root-owned work
# folders unchanged; then the genuine signed NEW package, which must install.
# The polkit password prompt itself cannot be shown in CI; it is checked on the owner's machine.
#
# Usage: RBSB_DEB_TEST_DISPOSABLE=1 tools/tests/test_pkg3_helper.sh DIR
#   DIR holds: old.deb (trusting the test key), new.deb, new.deb.manifest.json, new.deb.manifest.json.sig,
#   new.deb.manifest.json.other.sig (signed by an untrusted test key), old.deb.manifest.json(.sig).
#   The .deb files keep their real names; the script finds them by role.
set -uo pipefail
[[ "${RBSB_DEB_TEST_DISPOSABLE:-}" == 1 ]] || { echo "refusing: installs packages system-wide; run only on a throwaway system with RBSB_DEB_TEST_DISPOSABLE=1" >&2; exit 2; }
[[ "$(id -u)" == 0 ]] || { echo "refusing: needs root (a throwaway container)" >&2; exit 2; }
[[ $# -eq 1 && -d "$1" ]] || { echo "usage: $0 DIR" >&2; exit 2; }
IN="$(readlink -f "$1")"
export DEBIAN_FRONTEND=noninteractive
PKG=rbsb-tower-beta
HELPER=/usr/libexec/$PKG/install-update
U=rbsbupdater
FAIL=0
pass() { echo "  PASS $*"; }
fail() { echo "  FAIL $*"; FAIL=1; }
ver() { dpkg-query -W -f='${Version}' "$PKG" 2>/dev/null; }

OLD="$(ls "$IN"/*.deb | sort -V | head -1)"; NEW="$(ls "$IN"/*.deb | sort -V | tail -1)"
[[ "$OLD" != "$NEW" ]] || { echo "need two packages in $IN" >&2; exit 2; }
OLDV="$(dpkg-deb -f "$OLD" Version)"; NEWV="$(dpkg-deb -f "$NEW" Version)"
echo "== PKG3 helper: $OLDV -> $NEWV on $(grep PRETTY_NAME /etc/os-release | cut -d= -f2)"

id "$U" >/dev/null 2>&1 || useradd -m -s /bin/bash "$U"
UID_U="$(id -u "$U")"; H="$(getent passwd "$U" | cut -d: -f6)"
DATA="$H/.local/share/RBSB-Tower-Beta"
runuser -u "$U" -- mkdir -p "$DATA/saves"
runuser -u "$U" -- sh -c "printf 'synthetic save' > '$DATA/saves/slot_1.rbsbsave'"
saves_sum() { (cd "$DATA" && find . -type f -print0 | LC_ALL=C sort -z | xargs -0 sha256sum); }
BEFORE_SAVES="$(saves_sum)"

# The user's own copies of the inputs (as the game would pass them: user-owned, in the user's folder).
W="$H/pkg3-inputs"; runuser -u "$U" -- mkdir -p "$W"
stage() { # stage NAME SOURCE: a user-owned copy named NAME
  install -o "$U" -g "$(id -gn "$U")" -m 0644 "$2" "$W/$1"
}
NEWN="$(basename "$NEW")"
stage "$NEWN" "$NEW"
stage new.manifest.json "$NEW.manifest.json"
stage new.sig "$NEW.manifest.json.sig"

apt-get update -qq >/dev/null 2>&1 || true
if apt-get install -y -qq "$OLD" >/dev/null 2>&1; then pass "installed $OLDV with its dependencies"; else fail "install $OLDV"; exit 1; fi
[[ -x "$HELPER" ]] && pass "helper installed" || fail "helper installed"
[[ "$(stat -c '%U %a' "$HELPER")" == "root 755" ]] && pass "helper is root-owned 0755" || fail "helper ownership $(stat -c '%U %a' "$HELPER")"
POL=/usr/share/polkit-1/actions/org.rbsb.tower-beta.install-update.policy
grep -q '<allow_active>auth_admin</allow_active>' "$POL" && grep -q "exec.path\">$HELPER<" "$POL" \
  && pass "polkit action: admin password every time, for this helper only" || fail "polkit action"
command -v pkexec >/dev/null && pass "pkexec present (dependency)" || fail "pkexec missing"
command -v openssl >/dev/null && command -v python3 >/dev/null && pass "openssl and python3 present (dependencies)" || fail "openssl/python3 missing"
TR=/opt/$PKG/trust/trust.json
[[ "$(stat -c '%U %a' "$TR" 2>/dev/null)" == "root 644" ]] && pass "trusted keys file root-owned 0644" || fail "trusted keys file"

refused() { # refused WHAT EXPECTED_TEXT DEB MANIFEST SIG [env...]
  local what="$1" text="$2"; shift 2
  local out code
  out="$(env PKEXEC_UID="$UID_U" "$HELPER" "$@" 2>&1)"; code=$?
  if [[ $code -eq 3 && "$out" == *"$text"* && "$(ver)" == "$OLDV" ]]; then pass "refused: $what"
  else fail "refused: $what (exit $code, version $(ver)): $out"; fi
}
T="$W/t"; runuser -u "$U" -- mkdir -p "$T"
# 1. not newer: the installed version's own signed description and package
stage "$(basename "$OLD")" "$OLD"; stage old.manifest.json "$OLD.manifest.json"; stage old.sig "$OLD.manifest.json.sig"
refused "the installed version again" "not newer" "$W/$(basename "$OLD")" "$W/old.manifest.json" "$W/old.sig"
# 2. one byte changed in the package
runuser -u "$U" -- mkdir -p "$T/flip"; install -o "$U" -m 0644 "$NEW" "$T/flip/$NEWN"
printf '\x00' | dd of="$T/flip/$NEWN" bs=1 seek=2000 conv=notrunc status=none
refused "a package changed after signing" "SHA-256" "$T/flip/$NEWN" "$W/new.manifest.json" "$W/new.sig"
# 3. a truncated package
runuser -u "$U" -- mkdir -p "$T/short"; head -c 100000 "$NEW" > "$T/short/$NEWN"; chown "$U" "$T/short/$NEWN"
refused "a truncated package" "size" "$T/short/$NEWN" "$W/new.manifest.json" "$W/new.sig"
# 4. the description edited after signing
sed 's/"notes":"/"notes":"X/' "$W/new.manifest.json" > "$T/edited.json"; chown "$U" "$T/edited.json"
refused "a description edited after signing" "not signed by a trusted key" "$W/$NEWN" "$T/edited.json" "$W/new.sig"
# 5. signed by a key this build does not trust
stage other.sig "$NEW.manifest.json.other.sig"
refused "a signature by an untrusted key" "not signed by a trusted key" "$W/$NEWN" "$W/new.manifest.json" "$W/other.sig"
# 6. a symbolic link instead of the package
runuser -u "$U" -- mkdir -p "$T/link"; runuser -u "$U" -- ln -s "$W/$NEWN" "$T/link/$NEWN"
refused "a link to the package" "cannot be opened" "$T/link/$NEWN" "$W/new.manifest.json" "$W/new.sig"
# 7. files that do not belong to the user who asked
mkdir -p "$T/root"; cp "$NEW" "$T/root/$NEWN"
refused "a package owned by someone else" "does not belong" "$T/root/$NEWN" "$W/new.manifest.json" "$W/new.sig"
# 8. the right bytes under another name
runuser -u "$U" -- cp "$W/$NEWN" "$T/renamed.deb"
refused "a package under another name" "not the one the description names" "$T/renamed.deb" "$W/new.manifest.json" "$W/new.sig"
# 9. the older package presented with the newer description
runuser -u "$U" -- mkdir -p "$T/swap"; install -o "$U" -m 0644 "$OLD" "$T/swap/$NEWN"
refused "the older package under the newer description" "not the signed one" "$T/swap/$NEWN" "$W/new.manifest.json" "$W/new.sig"
# 10. usage and non-root
out="$("$HELPER" 2>&1)"; [[ $? -eq 2 ]] && pass "usage error without arguments" || fail "usage: $out"
out="$(runuser -u "$U" -- "$HELPER" "$W/$NEWN" "$W/new.manifest.json" "$W/new.sig" 2>&1)"
[[ $? -eq 2 && "$(ver)" == "$OLDV" ]] && pass "refuses to run without root (pkexec)" || fail "non-root run: $out"
[[ "$(saves_sum)" == "$BEFORE_SAVES" ]] && pass "saves unchanged after every refusal" || fail "saves changed"
[[ -z "$(ls -d /var/tmp/rbsb-tower-beta-install-* 2>/dev/null)" ]] && pass "no work folders left behind" || fail "work folders left"

# The genuine signed update.
out="$(env PKEXEC_UID="$UID_U" "$HELPER" "$W/$NEWN" "$W/new.manifest.json" "$W/new.sig" 2>&1)"; code=$?
if [[ $code -eq 0 && "$(ver)" == "$NEWV" ]]; then pass "the signed update installs: $OLDV -> $NEWV"; else fail "signed update (exit $code, version $(ver)): $out"; fi
[[ "$(saves_sum)" == "$BEFORE_SAVES" ]] && pass "saves unchanged by the update" || fail "saves changed by the update"
[[ -z "$(ls -d /var/tmp/rbsb-tower-beta-install-* 2>/dev/null)" ]] && pass "work folder removed after installing" || fail "work folder left"
refused2() { local out code; out="$(env PKEXEC_UID="$UID_U" "$HELPER" "$@" 2>&1)"; code=$?; [[ $code -eq 3 && "$(ver)" == "$NEWV" ]]; }
refused2 "$W/$NEWN" "$W/new.manifest.json" "$W/new.sig" && pass "replaying the same update is refused" || fail "replay accepted"
refused2 "$W/$(basename "$OLD")" "$W/old.manifest.json" "$W/old.sig" && pass "the older signed update is refused (no downgrade)" || fail "downgrade accepted"

apt-get purge -y -qq "$PKG" >/dev/null 2>&1
[[ "$(saves_sum)" == "$BEFORE_SAVES" ]] && pass "purge leaves the saves" || fail "purge touched saves"
[[ $FAIL -eq 0 ]] && echo "PKG3 helper: ALL PASSED" || echo "PKG3 helper: FAILURES"
exit $FAIL
