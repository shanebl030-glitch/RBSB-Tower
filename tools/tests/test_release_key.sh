#!/usr/bin/env bash
# Option A release signing (James 8196930430): tests for tools/release/rbsb-release.
# Everything here uses TEST keys and TEST passphrases made in a throwaway folder that is deleted at
# the end. No production key is ever made, asked for or used by this test, by CI or by Claude.
#
# Positive: key made encrypted (AES-256, PBKDF2-SHA256, 600,000 rounds) with private permissions;
# fingerprint and trust file agree with the game's own code; a signed description verifies with
# OpenSSL, the tool and (when Godot is present) the game's verifier; rotation and revocation files
# are read by the game; the passphrase prompt works on a real terminal without echo.
# Negative, each with a clear reason, exit 1 and no signature file or temporary file left behind:
# wrong passphrase, wrong key, modified/missing/renamed package, modified description, retired key,
# revoked key, unknown key, existing signature, unencrypted key, readable key, linked key, failing
# OpenSSL. The passphrase never appears in any command line, environment, output or file.
# Needs: python3 (3.10+), openssl, dpkg-deb. Godot checks run only if `godot` is on PATH.
# Created By Shane BlackbuRn
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
TOOL="$ROOT/tools/release/rbsb-release"
W="$(mktemp -d "${TMPDIR:-/tmp}/rbsb-release-test.XXXXXX")"
trap 'rm -rf "$W"' EXIT
PASS=0; FAIL=0
ok()  { echo "  ok   $1"; PASS=$((PASS + 1)); }
bad() { echo "  FAIL $1"; FAIL=$((FAIL + 1)); }
check() { if eval "$2"; then ok "$1"; else bad "$1"; fi; }
PW1="test-only passphrase ALPHA-7f3c91"   # TEST passphrases (never real)
PW2="test-only passphrase BRAVO-2b8e44"
run() { python3 -I "$TOOL" "$@"; }
# with_pw PASSPHRASE CMD...: runs the tool with the passphrase on descriptor 3, never in arguments.
with_pw() { local p="$1"; shift; run "$@" --passphrase-fd 3 3< <(printf '%s\n' "$p"); }
# A signing attempt must leave nothing: no .sig and no temporary folder beside the description.
nothing_left() { [ ! -e "$1.sig" ] && [ -z "$(find "$(dirname "$1")" -maxdepth 1 -name '.rbsb-sign-*' -print -quit)" ]; }

fake_deb() { # fake_deb DIR VERSION: a tiny real Debian package named as the beta would be
  local d="$1/pkg-$2"; mkdir -p "$d/DEBIAN" "$d/opt/rbsb-tower-beta"
  printf 'Package: rbsb-tower-beta\nVersion: %s\nArchitecture: amd64\nMaintainer: Test <test@invalid>\nDescription: test package\n' "$2" > "$d/DEBIAN/control"
  echo "$2" > "$d/opt/rbsb-tower-beta/VERSION"
  dpkg-deb --root-owner-group --build "$d" "$1/rbsb-tower-beta_$2_amd64.deb" >/dev/null && rm -rf "$d"
}
describe() { # describe DEB KEY_ID: the canonical description, written exactly as the build writes it
  python3 -I - "$1" "$2" <<'EOF'
import hashlib, json, os, re, sys
deb, key_id = sys.argv[1], sys.argv[2]
v = re.search(r"_([^_]+)_amd64\.deb$", deb).group(1)
m = {"architecture": "amd64", "build_commit": "0" * 40, "channel": "beta",
     "deb": {"name": os.path.basename(deb), "sha256": hashlib.sha256(open(deb, "rb").read()).hexdigest(),
             "size": os.path.getsize(deb)},
     "key_id": key_id, "kind": "deb", "manifest_version": 2, "notes": "Test package " + v + ".",
     "package": "rbsb-tower-beta", "platform": "linux-x86_64", "product": "RBSB-Tower",
     "sequence": int(v.split("~beta")[1]), "version": v}
open(deb + ".manifest.json", "wb").write(json.dumps(m, sort_keys=True, separators=(",", ":")).encode("ascii"))
EOF
}

echo "rbsb-release tests ($(python3 --version), $(openssl version | cut -d' ' -f1-2))"
[ -f "$TOOL" ] || { bad "the tool exists at tools/release/rbsb-release"; echo "rbsb-release: $PASS passed, $FAIL failed"; exit 1; }

# --- 1. Key generation --------------------------------------------------------------------------
K="$W/keyA"; KB="$W/keyB"
with_pw "$PW1" keygen "$K" > "$W/keygen.out" 2>&1; rc=$?
check "keygen succeeds" "[ $rc -eq 0 ]"
check "the key folder is private (0700)" "[ \"\$(stat -c %a "$K")\" = 700 ]"
check "the private key file is private (0600)" "[ \"\$(stat -c %a "$K/release-key.enc.pem")\" = 600 ]"
check "the private key is stored encrypted (PKCS#8)" "head -1 '$K/release-key.enc.pem' | grep -qx -- '-----BEGIN ENCRYPTED PRIVATE KEY-----'"
check "no unencrypted private key exists anywhere in the folder" "! grep -rlq -- 'BEGIN PRIVATE KEY\|BEGIN RSA PRIVATE KEY' '$K'"
asn="$(openssl asn1parse -in "$K/release-key.enc.pem" 2>/dev/null)"
check "encryption is AES-256-CBC" "grep -q ':aes-256-cbc' <<<\"\$asn\""
check "key derivation is PBKDF2 with HMAC-SHA256" "grep -q ':PBKDF2' <<<\"\$asn\" && grep -q ':hmacWithSHA256' <<<\"\$asn\""
check "PBKDF2 uses 600,000 rounds" "grep -q 'INTEGER *:0927C0' <<<\"\$asn\""
check "the key is RSA-3072" "openssl pkey -in '$K/release-key.enc.pem' -passin fd:3 -noout -text 3< <(printf '%s\n' '$PW1') 2>/dev/null | grep -q 'Private-Key: (3072 bit'"
check "the public key, key id, trust file and recovery note are written" "[ -f '$K/release-key.pub.pem' ] && [ -f '$K/KEY-ID.txt' ] && [ -f '$K/trust.json' ] && [ -f '$K/RECOVERY-NOTE.txt' ]"
check "only the public key is exported (no private material in the public files)" "! grep -lq 'PRIVATE' '$K/release-key.pub.pem' '$K/KEY-ID.txt' '$K/trust.json' '$K/RECOVERY-NOTE.txt'"
KID="$(run key-id "$K/release-key.pub.pem")"
check "key-id is the SHA-256 of the public key (the game's definition)" "[ \"$KID\" = \"\$(openssl pkey -pubin -in '$K/release-key.pub.pem' -outform DER | sha256sum | cut -c1-64)\" ]"
check "KEY-ID.txt matches" "grep -q '$KID' '$K/KEY-ID.txt'"
check "check-key accepts the right passphrase and names the key" "with_pw '$PW1' check-key '$K/release-key.enc.pem' 2>&1 | grep -q '$KID'"
out="$(with_pw "wrong passphrase 123" check-key "$K/release-key.enc.pem" 2>&1)"; rc=$?
check "check-key refuses a wrong passphrase clearly" "[ $rc -eq 1 ] && grep -qi 'passphrase' <<<\"\$out\""
mkdir -p "$W/exists"; touch "$W/exists/x"
with_pw "$PW1" keygen "$W/exists" >/dev/null 2>&1; rc=$?
check "keygen refuses an existing folder and leaves it unchanged" "[ $rc -eq 1 ] && [ \"\$(ls '$W/exists')\" = x ]"
with_pw "short" keygen "$W/shortpw" >/dev/null 2>&1; rc=$?
check "keygen refuses a passphrase shorter than 12 characters, writing nothing" "[ $rc -eq 1 ] && [ ! -e '$W/shortpw' ]"
check "keygen leaves no temporary folder behind" "[ -z \"\$(find '$W' -maxdepth 1 -name '*.rbsb-keygen-*' -print -quit)\" ]"
setsid -w python3 -I "$TOOL" keygen "$W/nopw" < /dev/null >/dev/null 2>&1; rc=$?
check "without a terminal or --passphrase-fd, keygen refuses instead of reading a passphrase from stdin" "[ $rc -eq 1 ] && [ ! -e '$W/nopw' ]"
with_pw "$PW2" keygen "$KB" >/dev/null 2>&1
KIDB="$(run key-id "$KB/release-key.pub.pem")"

# --- 1b. Passphrase length limits (James 8198582718: OpenSSL keeps only 1023 bytes) -------------
# The limit is 512 UTF-8 bytes, checked before OpenSSL sees anything, for terminal and descriptor
# input alike; nothing is ever truncated.
mk() { python3 -I -c 'import sys; sys.stdout.write(eval(sys.argv[1]))' "$1"; }   # builds test strings
P512="$(mk '"p"*511+"Z"')"; P512X="$(mk '"p"*511+"Y"')"
with_pw "$P512" keygen "$W/k512" >/dev/null 2>&1; rc=$?
check "a 512-byte passphrase is accepted" "[ $rc -eq 0 ]"
check "it opens the key" "with_pw '$P512' check-key '$W/k512/release-key.enc.pem' >/dev/null 2>&1"
check "the same passphrase with only its last byte changed is refused (nothing truncated)" "! with_pw '$P512X' check-key '$W/k512/release-key.enc.pem' >/dev/null 2>&1"
out="$(with_pw "$(mk '"p"*513')" keygen "$W/k513" 2>&1)"; rc=$?
check "a 513-byte passphrase is refused at keygen, nothing written, with the limit named" "[ $rc -eq 1 ] && [ ! -e '$W/k513' ] && grep -q '512' <<<\"\$out\""
out="$(with_pw "$(mk '"p"*1024')" check-key "$W/k512/release-key.enc.pem" 2>&1)"; rc=$?
check "an over-long passphrase is refused for check-key too, as too long (not as wrong)" "[ $rc -eq 1 ] && grep -q '512' <<<\"\$out\""
PM="$(mk '"\u00e9"*256')"; PMX="$(mk '"\u00e9"*255+"\u00e8"')"
with_pw "$PM" keygen "$W/kmb" >/dev/null 2>&1; rc=$?
check "multibyte: 256 two-byte characters (512 bytes) are accepted" "[ $rc -eq 0 ] && with_pw '$PM' check-key '$W/kmb/release-key.enc.pem' >/dev/null 2>&1"
check "multibyte: a different last character of the same byte length is refused" "! with_pw '$PMX' check-key '$W/kmb/release-key.enc.pem' >/dev/null 2>&1"
with_pw "$(mk '"\u00e9"*256+"a"')" keygen "$W/kmb513" >/dev/null 2>&1; rc=$?
check "multibyte: 257 characters but 513 bytes are refused (bytes are counted)" "[ $rc -eq 1 ] && [ ! -e '$W/kmb513' ]"
with_pw "$(mk '"\u20ac"*171')" keygen "$W/keuro" >/dev/null 2>&1; rc=$?
check "multibyte: 171 three-byte characters (513 bytes) are refused" "[ $rc -eq 1 ] && [ ! -e '$W/keuro' ]"
out="$(run check-key "$K/release-key.enc.pem" --passphrase-fd 3 3< <(printf '%s\nextra line\n' "$PW1") 2>&1)"; rc=$?
check "descriptor input with a second line is refused, not cut at the first line" "[ $rc -eq 1 ] && grep -qi 'one line' <<<\"\$out\""
out="$(run check-key "$K/release-key.enc.pem" --passphrase-fd 3 3< <(mk '"q"*5000') 2>&1)"; rc=$?
check "descriptor input of 5000 bytes is refused, not truncated" "[ $rc -eq 1 ] && grep -q '512' <<<\"\$out\""
check "descriptor input without a final newline is accepted" "run check-key '$K/release-key.enc.pem' --passphrase-fd 3 3< <(printf '%s' '$PW1') | grep -q '$KID'"
check "descriptor input with a Windows line ending is accepted" "run check-key '$K/release-key.enc.pem' --passphrase-fd 3 3< <(printf '%s\r\n' '$PW1') | grep -q '$KID'"

# --- 2. Trust files -----------------------------------------------------------------------------
check "the trust file holds exactly the new key, active from beta 1" "python3 -I -c 'import json,sys; t=json.load(open(sys.argv[1])); k=t[\"keys\"]; sys.exit(not(len(k)==1 and k[0][\"key_id\"]==sys.argv[2] and k[0][\"status\"]==\"active\" and k[0][\"valid_from\"]==1))' '$K/trust.json' '$KID'"
run trust-new "$K/release-key.pub.pem" "$W/trust-new.json" >/dev/null
check "trust-new writes the same bytes as keygen's trust file" "cmp -s '$W/trust-new.json' '$K/trust.json'"
run trust-new "$K/release-key.pub.pem" "$W/trust-new.json" >/dev/null 2>&1; rc=$?
check "trust-new never overwrites" "[ $rc -eq 1 ]"
run trust-new "$K/release-key.enc.pem" "$W/trust-priv.json" >/dev/null 2>&1; rc=$?
check "trust-new refuses a private key file" "[ $rc -eq 1 ] && [ ! -e '$W/trust-priv.json' ]"
run trust-rotate "$K/trust.json" "$KB/release-key.pub.pem" 3 "$W/trust-rotated.json" >/dev/null; rc=$?
check "trust-rotate: key A valid for betas 1-2, key B from beta 3" "[ $rc -eq 0 ] && python3 -I -c 'import json,sys; k={e[\"key_id\"]:e for e in json.load(open(sys.argv[1]))[\"keys\"]}; a,b=k[sys.argv[2]],k[sys.argv[3]]; sys.exit(not(a[\"status\"]==\"retired\" and a[\"valid_before\"]==3 and b[\"status\"]==\"active\" and b[\"valid_from\"]==3))' '$W/trust-rotated.json' '$KID' '$KIDB'"
run trust-revoke "$W/trust-rotated.json" "$KID" "$W/trust-revoked.json" >/dev/null; rc=$?
check "trust-revoke marks key A revoked" "[ $rc -eq 0 ] && grep -q '\"revoked\"' '$W/trust-revoked.json'"
run trust-rotate "$K/trust.json" "$K/release-key.pub.pem" 3 "$W/trust-same.json" >/dev/null 2>&1; rc=$?
check "trust-rotate refuses rotating to the same key" "[ $rc -eq 1 ] && [ ! -e '$W/trust-same.json' ]"
if command -v godot >/dev/null 2>&1; then
  (cd "$ROOT" && godot --headless --path . --script res://tools/package/trust_file.gd -- "$K/release-key.pub.pem" "$W/trust-godot.json" >/dev/null 2>&1)
  check "keygen's trust file is byte-identical to the game tool's (tools/package/trust_file.gd)" "cmp -s '$W/trust-godot.json' '$K/trust.json'"
  gt="$(cd "$ROOT" && godot --headless --path . --script res://tools/tests/release_trust_check.gd -- \
        "$W/trust-rotated.json" "$KID:2" "$KID:3" "$KIDB:2" "$KIDB:3" "$W/trust-revoked.json" "$KID:2" "$KIDB:3" 2>/dev/null | grep '^TRUST')"
  check "the game reads the rotated file: A valid for beta 2, not 3; B valid for 3, not 2" "grep -qx 'TRUST trust-rotated.json ok $KID:2=yes $KID:3=no $KIDB:2=no $KIDB:3=yes' <<<\"\$gt\""
  check "the game reads the revoked file: A never valid, B still valid" "grep -qx 'TRUST trust-revoked.json ok $KID:2=no $KIDB:3=yes' <<<\"\$gt\""
else
  echo "  skip game-side trust checks (godot not on PATH; CI's test-and-build job runs them)"
fi

# --- 3. Signing: the positive path --------------------------------------------------------------
R="$W/rel"; mkdir -p "$R"
fake_deb "$R" "0.2.0~beta2"; DEB="$R/rbsb-tower-beta_0.2.0~beta2_amd64.deb"; describe "$DEB" "$KID"; M="$DEB.manifest.json"
out="$(with_pw "$PW1" sign "$M" --key "$K/release-key.enc.pem" --trust "$K/trust.json" --yes 2>&1)"; rc=$?
check "sign succeeds and says what it signed" "[ $rc -eq 0 ] && grep -q '0.2.0~beta2' <<<\"\$out\" && grep -q 'Signed' <<<\"\$out\""
check "the signature is one RSA-3072 signature (384 bytes)" "[ \"\$(stat -c %s '$M.sig')\" = 384 ]"
check "OpenSSL verifies it against the exported public key" "openssl dgst -sha256 -verify '$K/release-key.pub.pem' -signature '$M.sig' '$M' >/dev/null"
check "the tool verifies it against the trust file, package included" "run verify '$M' --trust '$K/trust.json' | grep -q '^VERIFIED'"
check "signing leaves no temporary folder" "[ -z \"\$(find '$R' -maxdepth 1 -name '.rbsb-sign-*' -print -quit)\" ]"
if command -v godot >/dev/null 2>&1; then
  check "the game's verifier accepts it" "(cd '$ROOT' && godot --headless --path . --script res://tools/su1/rbsb_sign.gd -- --verify '$M' '$M.sig' --trust-key '$K/release-key.pub.pem' 2>/dev/null | grep -q '^VERIFIED')"
fi
sig_before="$(sha256sum < "$M.sig")"
with_pw "$PW1" sign "$M" --key "$K/release-key.enc.pem" --trust "$K/trust.json" --yes >/dev/null 2>&1; rc=$?
check "an existing signature is never overwritten" "[ $rc -eq 1 ] && [ \"\$(sha256sum < '$M.sig')\" = \"$sig_before\" ]"

# --- 4. Signing: refusals (nothing written) -----------------------------------------------------
fresh() { # fresh NAME VERSION KEY_ID: a new release folder with a package and its description
  local d="$W/$1"; mkdir -p "$d"; fake_deb "$d" "$2"; describe "$d/rbsb-tower-beta_$2_amd64.deb" "$3"
  echo "$d/rbsb-tower-beta_$2_amd64.deb.manifest.json"
}
refused() { # refused LABEL REASON_REGEX MANIFEST PASSPHRASE ARGS...
  local label="$1" why="$2" m="$3" p="$4"; shift 4
  local o; o="$(with_pw "$p" sign "$m" "$@" --yes 2>&1)"; local rc=$?
  if [ $rc -eq 1 ] && grep -qiE "$why" <<<"$o" && nothing_left "$m"; then ok "$label"; else bad "$label (exit $rc: $o)"; fi
}
m="$(fresh wrongpw 0.2.0~beta2 "$KID")"
refused "wrong passphrase: refused, no signature" "passphrase" "$m" "not the passphrase 99" --key "$K/release-key.enc.pem" --trust "$K/trust.json"
m="$(fresh wrongkey 0.2.0~beta2 "$KID")"
refused "wrong key (B's file for a description naming A): refused" "not the key|names key" "$m" "$PW2" --key "$KB/release-key.enc.pem" --trust "$K/trust.json"
m="$(fresh unknown 0.2.0~beta2 "$KIDB")"
refused "a key that is not in the trust file: refused before the passphrase is used" "not in the trust" "$m" "$PW2" --key "$KB/release-key.enc.pem" --trust "$K/trust.json"
m="$(fresh modpkg 0.2.0~beta2 "$KID")"; printf 'X' >> "${m%.manifest.json}"
refused "modified package (one byte appended): refused" "size|SHA-256" "$m" "$PW1" --key "$K/release-key.enc.pem" --trust "$K/trust.json"
m="$(fresh flipped 0.2.0~beta2 "$KID")"; deb="${m%.manifest.json}"
python3 -I -c 'import sys; p=sys.argv[1]; b=bytearray(open(p,"rb").read()); b[-1]^=1; open(p,"wb").write(b)' "$deb"
refused "modified package (same size, one bit flipped): refused" "SHA-256" "$m" "$PW1" --key "$K/release-key.enc.pem" --trust "$K/trust.json"
m="$(fresh missing 0.2.0~beta2 "$KID")"; rm "${m%.manifest.json}"
refused "package missing beside the description: refused" "package.*(not found|missing)|cannot find" "$m" "$PW1" --key "$K/release-key.enc.pem" --trust "$K/trust.json"
m="$(fresh relabel 0.2.0~beta2 "$KID")"; d="$(dirname "$m")"; fake_deb "$d/other" "0.2.0~beta3"
cp "$d/other/rbsb-tower-beta_0.2.0~beta3_amd64.deb" "${m%.manifest.json}"; describe "${m%.manifest.json}" "$KID"
refused "a beta3 package renamed as beta2 (description rewritten to match): refused" "package says|version" "$m" "$PW1" --key "$K/release-key.enc.pem" --trust "$K/trust.json"
m="$(fresh noncanon 0.2.0~beta2 "$KID")"; python3 -I -c 'import json,sys; p=sys.argv[1]; d=json.load(open(p)); open(p,"w").write(json.dumps(d, sort_keys=True, separators=(", ", ": ")))' "$m"
refused "a description not in canonical form: refused" "canonical" "$m" "$PW1" --key "$K/release-key.enc.pem" --trust "$K/trust.json"
m="$(fresh retired 0.2.0~beta3 "$KID")"
refused "retired key: A cannot sign beta 3 after rotation to B at 3" "not valid for|retired" "$m" "$PW1" --key "$K/release-key.enc.pem" --trust "$W/trust-rotated.json"
m="$(fresh beforeexp 0.2.0~beta2 "$KID")"
o="$(with_pw "$PW1" sign "$m" --key "$K/release-key.enc.pem" --trust "$W/trust-rotated.json" --yes 2>&1)"
check "the same retired key may still sign beta 2 (inside its validity)" "[ -f '$m.sig' ]"
m="$(fresh newkey 0.2.0~beta3 "$KIDB")"
o="$(with_pw "$PW2" sign "$m" --key "$KB/release-key.enc.pem" --trust "$W/trust-rotated.json" --yes 2>&1)"
check "the new key B signs beta 3" "[ -f '$m.sig' ] && run verify '$m' --trust '$W/trust-rotated.json' | grep -q '^VERIFIED'"
m="$(fresh revoked 0.2.0~beta2 "$KID")"
refused "revoked key: refused even inside its old validity" "revoked|not valid for" "$m" "$PW1" --key "$K/release-key.enc.pem" --trust "$W/trust-revoked.json"
# Unsafe key files.
m="$(fresh unenc 0.2.0~beta2 "$KID")"
openssl pkey -in "$K/release-key.enc.pem" -passin fd:3 -out "$W/plain.pem" 3< <(printf '%s\n' "$PW1") 2>/dev/null; chmod 600 "$W/plain.pem"
refused "an unencrypted private key file: refused" "not passphrase-protected|encrypted" "$m" "$PW1" --key "$W/plain.pem" --trust "$K/trust.json"
cp "$K/release-key.enc.pem" "$W/readable.pem"; chmod 644 "$W/readable.pem"
m="$(fresh readable 0.2.0~beta2 "$KID")"
refused "a key file others can read (0644): refused" "permission|chmod 600|readable" "$m" "$PW1" --key "$W/readable.pem" --trust "$K/trust.json"
ln -s "$K/release-key.enc.pem" "$W/linked.pem"
m="$(fresh linked 0.2.0~beta2 "$KID")"
refused "a key file reached through a symbolic link: refused" "link|ordinary file" "$m" "$PW1" --key "$W/linked.pem" --trust "$K/trust.json"
# OpenSSL failing at the signing step itself: nothing is left behind.
mkdir -p "$W/fakebin"; cat > "$W/fakebin/openssl" <<EOF
#!/bin/sh
case " \$* " in *" -sign "*) echo "simulated failure" >&2; exit 1;; esac
exec $(command -v openssl) "\$@"
EOF
chmod +x "$W/fakebin/openssl"
m="$(fresh opensslfail 0.2.0~beta2 "$KID")"
o="$(PATH="$W/fakebin:$PATH" python3 -I "$TOOL" sign "$m" --key "$K/release-key.enc.pem" --trust "$K/trust.json" --yes --passphrase-fd 3 3< <(printf '%s\n' "$PW1") 2>&1)"; rc=$?
check "OpenSSL failing while signing: refused, no partial signature, no temporary files" "[ $rc -eq 1 ] && nothing_left '$m'"
# Defence in depth (James 8198582718): OpenSSL signs and verifies a private copy of the bytes that
# were validated, never the user's path, which could change during confirmation.
mkdir -p "$W/logbin"
printf '#!/bin/sh\nprintf "%%s\\n" "$*" >> "%s"\nexec %s "$@"\n' "$W/openssl-args.log" "$(command -v openssl)" > "$W/logbin/openssl"
chmod +x "$W/logbin/openssl"; : > "$W/openssl-args.log"
m="$(fresh copyonly 0.2.0~beta2 "$KID")"
PATH="$W/logbin:$PATH" python3 -I "$TOOL" sign "$m" --key "$K/release-key.enc.pem" --trust "$K/trust.json" --yes --passphrase-fd 3 3< <(printf '%s\n' "$PW1") >/dev/null 2>&1
PATH="$W/logbin:$PATH" python3 -I "$TOOL" verify "$m" --trust "$K/trust.json" >/dev/null 2>&1
check "signing gives OpenSSL a private copy of the validated description, not the user's file" "grep -- ' -sign ' '$W/openssl-args.log' | grep -q '/\.rbsb-sign-[^ ]*/manifest\.json\$' && ! grep -- ' -sign ' '$W/openssl-args.log' | tr ' ' '\n' | grep -qxF '$m'"
check "the signature check after signing also reads that private copy" "grep -- ' -verify ' '$W/openssl-args.log' | head -1 | grep -q '/\.rbsb-sign-[^ ]*/manifest\.json\$'"
check "verify reads a private copy too" "grep -- ' -verify ' '$W/openssl-args.log' | tail -1 | grep -q '/\.rbsb-verify-[^ ]*/manifest\.json\$' && ! grep -- ' -verify ' '$W/openssl-args.log' | tr ' ' '\n' | grep -qxF '$m'"
check "the signature made that way verifies" "[ -f '$m.sig' ] && run verify '$m' --trust '$K/trust.json' | grep -q '^VERIFIED'"

# Unconfirmed: no --yes and no terminal (setsid: no controlling terminal even when run from one).
m="$(fresh noconfirm 0.2.0~beta2 "$KID")"
o="$(setsid -w python3 -I "$TOOL" sign "$m" --key "$K/release-key.enc.pem" --trust "$K/trust.json" --passphrase-fd 3 3< <(printf '%s\n' "$PW1") < /dev/null 2>&1)"; rc=$?
check "without --yes or a terminal to confirm, nothing is signed" "[ $rc -eq 1 ] && nothing_left '$m'"

# --- 5. Verification refusals -------------------------------------------------------------------
cp -r "$R" "$W/tampered"; TM="$W/tampered/$(basename "$M")"
sed -i 's/Test package/Evil package/' "$TM"
check "verify refuses a description changed after signing" "! run verify '$TM' --trust '$K/trust.json' >/dev/null 2>&1"
check "verify refuses the signature against another key's trust file" "! run verify '$M' --trust '$KB/trust.json' >/dev/null 2>&1"
cp -r "$R" "$W/tampkg"; printf 'X' >> "$W/tampkg/$(basename "$DEB")"
check "verify refuses when the package beside it was changed" "! run verify '$W/tampkg/$(basename "$M")' --trust '$K/trust.json' >/dev/null 2>&1"

# --- 6. The passphrase stays out of command lines, environments, output and files ---------------
SECRET="test-only SECRET-MARKER-$$-q9z"
scan() { # samples every process's command line and environment while the tool runs
  while [ -e "$W/scanning" ]; do
    cat /proc/[0-9]*/cmdline /proc/[0-9]*/environ 2>/dev/null | tr '\0' '\n' | grep -c -- "SECRET-[M]ARKER-$$" >> "$W/scan.hits" # [M]: this grep's own arguments never match
  done
}
touch "$W/scanning"; : > "$W/scan.hits"; scan & SCAN=$!
with_pw "$SECRET" keygen "$W/keyS" > "$W/secret.out" 2>&1
m="$(fresh secret 0.2.0~beta2 "$(run key-id "$W/keyS/release-key.pub.pem")")"
with_pw "$SECRET" sign "$m" --key "$W/keyS/release-key.enc.pem" --trust "$W/keyS/trust.json" --yes >> "$W/secret.out" 2>&1
rm -f "$W/scanning"; wait $SCAN 2>/dev/null
samples=$(wc -l < "$W/scan.hits"); hits=$(awk '{s+=$1} END {print s+0}' "$W/scan.hits")
check "the passphrase never appeared in any process's arguments or environment ($samples samples)" "[ $samples -gt 5 ] && [ $hits -eq 0 ]"
check "the passphrase is not in the tool's output" "! grep -q 'SECRET-MARKER' '$W/secret.out'"
check "the passphrase is not in any file written" "! grep -rq 'SECRET-MARKER' '$W/keyS' '$(dirname "$m")'"
check "the signed release from that key verifies" "run verify '$m' --trust '$W/keyS/trust.json' | grep -q '^VERIFIED'"

# --- 7. A real terminal: prompts, no echo, confirmation --------------------------------------------
if python3 -I "$ROOT/tools/tests/release_pty.py" "$TOOL" "$W/pty" "$PW1" "$R"; then ok "on a terminal: passphrase asked twice without echo, mismatch refused, 'yes' confirms signing"; else bad "terminal prompts (see above)"; fi

# --- 8. Self-test on this machine ---------------------------------------------------------------------
o="$(run self-test 2>&1)"; rc=$?
check "self-test passes and names the OpenSSL and Python versions" "[ $rc -eq 0 ] && grep -q 'OpenSSL' <<<\"\$o\" && grep -q 'Python' <<<\"\$o\" && grep -q 'SELF-TEST PASSED' <<<\"\$o\""

echo "rbsb-release: $PASS passed, $FAIL failed"
[ $FAIL -eq 0 ] && echo "ALL PASSED"
[ $FAIL -eq 0 ]
