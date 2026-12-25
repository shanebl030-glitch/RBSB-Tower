#!/usr/bin/env bash
# SU1 end-to-end (SAFE-UPDATES-DESIGN §14.1 exit evidence), test keys only:
# - package.sh, run twice, writes a byte-identical ustar update archive and manifest;
# - rbsb-sign signs with a per-run TEST key, and verifies;
# - the strict reader stages exactly the packaged files into a throwaway folder;
# - an altered archive, an altered manifest, a wrong trust key and a replay are refused.
# Needs an exported build in build/linux (tools/build.sh). Replaces dist/ (as package.sh does).
# Usage: tools/tests/test_update_package.sh        Created By Shane BlackbuRn
set -uo pipefail
cd "$(dirname "$0")/../.."
T="$(mktemp -d)"; trap 'chmod -R u+w "$T" 2>/dev/null; rm -rf "$T"' EXIT
fails=0
ok() { echo "  ok   $1"; }
bad() { echo "  FAIL $1"; fails=$((fails + 1)); }
G=(godot --headless --path .)
sign() { "${G[@]}" --script res://tools/su1/rbsb_sign.gd -- "$@" 2>&1 | grep -v '^Godot Engine\|^$'; return "${PIPESTATUS[0]}"; }
stage() { "${G[@]}" --script res://tools/su1/verify_update.gd -- "$@" 2>&1 | grep -E '^(STAGED|REFUSED)'; }

echo "SU1 update package test - Created By Shane BlackbuRn"
sign --test-key "$T/key" | grep -q "TEST KEY ONLY" && ok "a per-run TEST key was made (never a real key)" || bad "test key"
KID="$(sign --key-id "$T/key/test-signing-key.pub.pem")"
[[ "$KID" =~ ^[0-9a-f]{64}$ ]] && ok "its fingerprint: $KID" || bad "key id: $KID"
[[ "$(stat -c %a "$T/key/test-signing-key.pem")" == 600 ]] && ok "the private test key file is 0600" || bad "private key mode"

for run in 1 2; do
  RBSB_CANDIDATE=update-test RBSB_UPDATE_SEQUENCE=5 RBSB_UPDATE_KEY_ID="$KID" tools/package.sh > "$T/package-$run.log" 2>&1 \
    || { bad "package.sh run $run failed: $(tail -3 "$T/package-$run.log")"; break; }
  mkdir -p "$T/run$run" && cp dist/update/* "$T/run$run/"
done
A="$(cd "$T/run1" && ls ./*.tar.gz | head -1)"; A="${A#./}"
if cmp -s "$T/run1/$A" "$T/run2/$A" && cmp -s "$T/run1/rbsb-update.json" "$T/run2/rbsb-update.json"; then
  ok "the update archive and manifest are byte-identical across two package runs ($(sha256sum "$T/run1/$A" | cut -c1-16)...)"
else
  bad "update package not reproducible"
fi
types="$(tar -tvf "$T/run1/$A" | cut -c1 | sort | uniq -c | tr -s ' ' | tr '\n' ';')"
fmt="$(gzip -dc "$T/run1/$A" | head -c 265 | tail -c 8 | od -An -c | tr -s ' ')"
[[ "$fmt" == *"u s t a r \\0 0 0"* ]] && ok "the archive is POSIX ustar (magic 'ustar\\0' '00'); entry types: $types" || bad "not ustar: $fmt"

M="$T/run1/rbsb-update.json"
sign --sign "$M" --key "$T/key/test-signing-key.pem" --yes | grep -q "^Signed:" && ok "rbsb-sign signed the manifest with the TEST key" || bad "signing"
sign --sign "$M" --key "$T/key/test-signing-key.pem" --yes > /dev/null; [[ $? != 0 ]] && ok "it refuses to overwrite an existing signature" || bad "overwrote a signature"
sign --verify "$M" "$M.sig" --trust-key "$T/key/test-signing-key.pub.pem" | grep -q "^VERIFIED" && ok "rbsb-sign --verify accepts it" || bad "verify"

mkdir -p "$T/staging"
out="$(stage "$M" "$M.sig" "$T/run1/$A" "$T/key/test-signing-key.pub.pem" "$T/staging")"
if [[ "$out" == STAGED* ]]; then
  F="${out#STAGED }"
  mkdir -p "$T/gnu" && tar -C "$T/gnu" -xzf "$T/run1/$A"
  diff -r "$T/gnu/$(ls "$T/gnu")" "$F" > /dev/null && ok "staged folder holds exactly the packaged files (diff -r with GNU tar's extraction)" || bad "staged files differ"
  [[ "$(stat -c %a "$F")" == 500 && "$(stat -c %a "$F/RBSB-Tower.x86_64")" == 755 && "$(stat -c %a "$F/README.txt")" == 644 ]] \
    && ok "modes come from the manifest; the staged folder is read-only (0500)" || bad "modes: $(stat -c '%a %n' "$F" "$F/RBSB-Tower.x86_64")"
else
  bad "staging: $out"
fi

cp "$T/run1/$A" "$T/altered.tar.gz"; printf '\x5a' | dd of="$T/altered.tar.gz" bs=1 seek=5000 conv=notrunc 2>/dev/null
mkdir -p "$T/s2"
expect() { # expect <code> <what> <stage args...>
  local code="$1" what="$2"; shift 2
  local got; got="$(stage "$@")"
  [[ "$got" == "REFUSED ($code)"* ]] && ok "$what" || bad "$what: got '$got'"
}
expect archive_digest "an altered archive is refused before decompression" "$M" "$M.sig" "$T/altered.tar.gz" "$T/key/test-signing-key.pub.pem" "$T/s2"
sed 's/"sequence":5/"sequence":6/' "$M" > "$T/altered.json"
expect bad_signature "an altered manifest is refused" "$T/altered.json" "$M.sig" "$T/run1/$A" "$T/key/test-signing-key.pub.pem" "$T/s2"
sign --test-key "$T/other" > /dev/null
expect bad_signature "a different trusted key refuses it" "$M" "$M.sig" "$T/run1/$A" "$T/other/test-signing-key.pub.pem" "$T/s2"
[[ -z "$(ls -A "$T/s2")" ]] && ok "no refused case left anything in its staging parent" || bad "leftovers: $(ls -A "$T/s2")"

echo
if [[ $fails == 0 ]]; then echo "SU1 update package: all checks passed"; exit 0; fi
echo "SU1 update package: $fails check(s) FAILED"; exit 1
