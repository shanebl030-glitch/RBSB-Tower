#!/usr/bin/env bash
# SU1 feasibility check (SAFE-UPDATES-DESIGN §14.3; James 8074288188 (d)): shows, at the system
# call level, which of the primitives the updater needs exist on this system, and which of them
# Godot provides by itself. Throwaway folder and a per-run TEST key only (never a real key).
# Needs: godot (4.7.2), strace, openssl (openssl is a test-time cross-check only, never a runtime
# dependency of the game or updater). Exit 0 = every expectation held.
# Usage: tools/su1/primitives_check.sh [report file]      Created By Shane BlackbuRn
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
REPORT="${1:-/dev/stdout}"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
fails=0
out() { echo "$*" >> "$REPORT"; }
[[ "$REPORT" != /dev/stdout ]] && : > "$REPORT"
ok() { out "  ok   $1"; }
bad() { out "  FAIL $1"; fails=$((fails + 1)); }
out "SU1 primitives check - Created By Shane BlackbuRn"
out "System: $(grep PRETTY_NAME /etc/os-release | cut -d= -f2) | kernel $(uname -r) | $(mv --version | head -1) | $(flock --version 2>&1 | head -1) | $(godot --version 2>/dev/null | head -1)"
out "Filesystem of the test folder: $(stat -f -c %T "$T")"
cd "$T"
out "== coreutils and util-linux (what the updater would call)"
mkdir d1
st="$(strace -e trace=mkdir,mkdirat mkdir d1 2>&1)"; [[ "$st" == *"EEXIST"* ]] && ok "mkdir is exclusive: EEXIST on an existing folder (staging and set-aside folders)" || bad "mkdir: $st"
echo src > s; echo dst > d
st="$(strace -e trace=renameat2 mv -n -T s d 2>&1)"; c=$?
[[ "$st" == *"RENAME_NOREPLACE) = -1 EEXIST"* && $c != 0 && "$(cat d)" == dst && -e s ]] \
  && ok "mv -n -T uses renameat2(RENAME_NOREPLACE), refuses (exit $c) and changes nothing" || bad "mv -n -T onto a file ($c): $st"
mkdir sd dd; echo keep > dd/k
st="$(strace -e trace=renameat2 mv -n -T sd dd 2>&1)"; c=$?
[[ "$st" == *"RENAME_NOREPLACE"* && $c != 0 && -d sd && "$(ls dd)" == k ]] && ok "the same for a folder: no nesting, no replacing (exit $c)" || bad "mv -n -T onto a folder ($c): $st"
st="$(strace -e trace=renameat2 mv -n -T s free 2>&1)"; c=$?
[[ "$st" == *"RENAME_NOREPLACE) = 0"* && $c == 0 && -e free ]] && ok "and renames atomically when the name is free" || bad "mv -n -T to a free name ($c): $st"
st="$(strace -e trace=fsync,fdatasync sync free . 2>&1)"
[[ "$(grep -c '^fsync(' <<< "$st")" == 2 ]] && ok "sync FILE DIR issues fsync on the file and on the folder" || bad "sync: $st"
( flock -n 9 && sleep 3 ) 9> lock & sleep 0.7
flock -n lock true; c=$?
[[ $c != 0 ]] && ok "flock -n: a second holder is refused (exit $c)" || bad "second flock got the lock"
wait
ln -s free link
st="$(strace -e trace=openat cat --version 2>&1 >/dev/null; find . -maxdepth 1 -type l -name link)"
[[ "$st" == *"./link"* ]] && ok "symlinks are detectable before opening (find -type l); Godot cannot open with O_NOFOLLOW, see the report" || bad "symlink detection"
out "== Godot 4.7.2 (what the updater build provides itself)"
openssl genpkey -algorithm RSA -pkeyopt rsa_keygen_bits:3072 -out test.pem 2>/dev/null
openssl pkey -in test.pem -pubout -out test.pub 2>/dev/null
printf 'RBSB-Tower SU1 test vector\n' > vector.txt
openssl dgst -sha256 -sign test.pem -out vector.openssl.sig vector.txt
head -c 2000000 /dev/zero | gzip -9 > bomb.gz
echo old > g-existing.txt
g="$(SU1_DIR="$T" strace -f -e trace=fsync,fdatasync -o "$T/godot.strace" godot --headless --script "$HERE/godot_primitives.gd" 2>/dev/null | grep '^CHECK ')"
val() { grep "^CHECK $1 " <<< "$g" | cut -d' ' -f3; }
[[ "$(val load_public)" == 0 && "$(val load_private)" == 0 ]] && ok "loads PEM RSA-3072 public and private keys (mbedTLS)" || bad "key load: $g"
[[ "$(val sha256)" == "$(sha256sum vector.txt | cut -d' ' -f1)" ]] && ok "SHA-256 equals sha256sum" || bad "sha256 differs"
[[ "$(val verify_openssl_sig)" == true ]] && ok "verifies an OpenSSL RSA-SHA256 signature" || bad "openssl signature not verified"
[[ "$(val verify_flipped_sig)" == false && "$(val verify_other_message)" == false ]] && ok "rejects a flipped signature bit and a changed message" || bad "accepted a bad signature"
openssl dgst -sha256 -verify test.pub -signature vector.godot.sig vector.txt >/dev/null 2>&1 \
  && ok "OpenSSL verifies Godot's signature (independent cross-check both ways)" || bad "openssl rejected Godot's signature"
[[ "$(val gunzip_over_cap_size)" == 0 && "$(val gunzip_under_cap_size)" == 2000000 ]] \
  && ok "bounded gunzip: a 2 MB bomb (1.9 KB gz) over a 64 KiB cap yields nothing; under the cap, exactly 2 MB" || bad "gunzip: $g"
[[ "$(grep -c 'fsync\|fdatasync' "$T/godot.strace")" == 0 ]] && ok "FINDING: Godot's file writes and close never fsync (0 calls); durability must use 'sync FILE DIR'" || bad "Godot fsynced (update the design)"
[[ "$(val dir_rename_result)" == 0 && "$(val dir_rename_replaced)" == true ]] && ok "FINDING: DirAccess.rename silently REPLACES an existing file; no-replace must use 'mv -n -T'" || bad "DirAccess.rename did not replace (update the design)"
out ""
if [[ $fails == 0 ]]; then out "SU1 primitives: all expectations held"; exit 0; fi
out "SU1 primitives: $fails expectation(s) FAILED"; exit 1
