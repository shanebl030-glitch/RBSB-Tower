# Release signing (Option A): owner guide and review notes

Owner decision: **Option A approved** (Shano, via James 8196930430). It closes
SAFE-UPDATES-DESIGN §14.3 (a): Shano's own release key, made and kept **offline on his
computer, encrypted with a passphrase only he knows**. The game trusts the public half. Nothing
here creates an online repository, a token or any account.

**Status: waiting for James's independent review and rebuild.** Shano makes his production key
only after James posts the tool's SHA-256 from his own check (§2). Until then, every key is a
throwaway TEST key made in a temporary folder, and CI and Claude never make, ask for or touch the
production key or its passphrase.

---

## 1. What the tool is

`tools/release/rbsb-release` is a single Python file (standard library only) that drives the
system's own OpenSSL. It has no build step, so the reviewed file is exactly what runs.

| | |
|---|---|
| Key | RSA-3072, exponent 65537 (the only kind the game and the root helper accept) |
| Storage | PKCS#8 **encrypted**: AES-256-CBC, key derived with PBKDF2-HMAC-SHA256, **600,000 rounds** |
| Signature | RSA PKCS#1 v1.5 over SHA-256 of the canonical description: what the game (`ManifestVerifier`) and the root helper (`openssl dgst -verify`) check |
| Key id | SHA-256 of the public key (DER SubjectPublicKeyInfo), the game's own definition |
| Needs | Python 3.10+ and OpenSSL 3; for signing, `dpkg-deb`. All three come with Linux Mint 21 and 22 |

**Secrets never go:**
- in a command-line argument (the tool has no passphrase option; `--passphrase-fd` takes a
  descriptor *number*, for automated tests);
- in an environment variable, the tool's output, a log or any file;
- to any network service: the tool makes no network connection.

**How the passphrase and key reach OpenSSL:**
- The passphrase is typed at a terminal prompt, without echo. It must be **12 characters to 512
  bytes** (UTF-8; for example 256 accented letters). OpenSSL silently keeps only the first 1,023
  bytes of a passphrase (James 8198582718), so anything longer than 512 bytes is refused, never
  cut short. Descriptor input for tests must be exactly one line; a second line or overlong data
  is refused.
- It reaches OpenSSL only through a pipe (`-pass fd:N`).
- When signing, the encrypted key also goes through a pipe (`/dev/fd/N`), so no copy of it is
  made.
- When the key is made, the unencrypted key exists only inside the pipe between
  `openssl genpkey` and `openssl pkcs8`. It is never written to disk.

**Files:**
- The key folder is `0700` and the key file `0600`.
- The tool refuses to use a key file that is:
  - a symbolic link;
  - owned by someone else;
  - readable by others;
  - not encrypted.

**Nothing is overwritten and nothing is half-written:**
- Results are built in a private temporary folder, checked, then moved into place.
- A failure leaves nothing behind.
- OpenSSL signs and checks a **private copy of exactly the bytes that were validated**, never the
  description's own path, which could be changed while the confirmation waits. The signature
  appears as `<description>.sig` only after it verifies against the trust file's copy of the key
  and the description on disk still holds those bytes.

**Signing refuses, before any passphrase is used, when:**
- the description is not canonical or not valid by the game's rules;
- the package beside it is missing, changed (size or SHA-256), or says a different name,
  architecture or version;
- the key is not in the trust file, is revoked, or is not valid for that beta (retired);
- a signature already exists.

After the passphrase, signing refuses a wrong passphrase, or a key file that is not the key the
description names. It always asks you to type `yes` after showing the version, package SHA-256,
commit and notes.

### Commands
```
rbsb-release self-test                       check this computer's OpenSSL with a throwaway key
rbsb-release keygen DIR                      make the release key in a new private folder DIR
rbsb-release check-key KEY                   test the passphrase (for example on a backup copy)
rbsb-release key-id PUBLIC.pem               print a public key's fingerprint
rbsb-release sign MANIFEST --key KEY --trust TRUST.json
rbsb-release verify MANIFEST --trust TRUST.json
rbsb-release trust-new PUBLIC.pem OUT.json
rbsb-release trust-rotate TRUST.json NEW_PUBLIC.pem FROM_BETA OUT.json
rbsb-release trust-revoke TRUST.json KEY_ID OUT.json
```
Exit codes: 0 done, 1 refused (with the reason), 2 usage error.

---

## 2. Independent review and rebuild (before any production key)

1. Claude names the **reviewed commit** C on PR #3 and the SHA-256 of `tools/release/rbsb-release`
   at C.
2. **James checks independently**, without using Claude's value:
   - reads the file at C;
   - computes `git show C:tools/release/rbsb-release | sha256sum` (and the same for the raw
     GitHub download at C);
   - runs `tools/tests/test_release_key.sh` on a machine of his choice;
   - posts the SHA-256 **he** computed.
3. "Rebuild" for this tool means getting the same bytes. There is no compiler and nothing is
   generated. Its only dependencies are the system packages listed below, installed from Linux
   Mint's own repositories (`apt policy python3 openssl dpkg` shows where each came from).
4. Shano downloads the file **at commit C** (§3, step 1) and checks it against **James's** value.
   Only if they match does he run it.

Versions checked by CI (job `pkg3-helper`, on the stock images; the tool's `self-test` prints them):

| System | Python | OpenSSL |
|---|---|---|
| Ubuntu 22.04 / Linux Mint 21 | 3.10 | 3.0.2 |
| Ubuntu 24.04 / Linux Mint 22.x | 3.12 | 3.0.13 |

---

## 3. Making the key (Shano, once, on his own computer)

Use a terminal window on your Mint computer. You do not need to be online after step 1.

1. **Get the tool at the reviewed commit and check it.** C is the commit named on PR #3:
   ```bash
   curl -fLo rbsb-release https://raw.githubusercontent.com/shanebl030-glitch/RBSB-Tower/C/tools/release/rbsb-release
   ```
   ```bash
   sha256sum rbsb-release
   ```
   The value must equal the one **James** posted. If it differs, stop and tell James.
2. **Self-test.** It makes and deletes a throwaway key, and must end with `SELF-TEST PASSED`:
   ```bash
   python3 -I rbsb-release self-test
   ```
3. **Choose a passphrase:** 12 characters to 512 bytes; best, five or more random words.
   - Write it on paper and keep the paper somewhere safe, **apart from** the USB sticks.
   - Never type it into email, chat, GitHub, a document or a password website.
4. **Make the key.** You will be asked for the passphrase twice:
   ```bash
   python3 -I rbsb-release keygen ~/RBSB-Release-Key
   ```
   The folder then holds:

   | File | What it is |
   |---|---|
   | `release-key.enc.pem` | Private, encrypted |
   | `release-key.pub.pem` | Public |
   | `trust.json` | Public |
   | `KEY-ID.txt` | The key's fingerprint |
   | `RECOVERY-NOTE.txt` | Recovery instructions; contains no secrets |
5. **Back it up twice.** Copy the whole folder to two USB sticks and keep them in different
   places. Then check each copy; it must print the same key id as `KEY-ID.txt`:
   ```bash
   python3 -I rbsb-release check-key /media/$USER/<USB>/RBSB-Release-Key/release-key.enc.pem
   ```
   USB sticks (FAT) do not keep file permissions. That is why the key is encrypted, and why the
   passphrase matters.
6. **Share only the public half.** Post the contents of `release-key.pub.pem` and the key id on
   PR #3 (both are public information). Never share `release-key.enc.pem`.
7. Claude builds the next beta with `tools/deb.sh --trust-key release-key.pub.pem`. Its
   PACKAGE-INFO shows "Trusted release key: <id>". Check that it is **your** key id before
   installing that build.

---

## 4. Signing a release (Shano, for each beta)

1. You receive the package `rbsb-tower-beta_<version>_amd64.deb` and its description
   `….deb.manifest.json`, built from a reviewed commit. Keep both files in one folder.
2. Sign:
   ```bash
   python3 -I rbsb-release sign rbsb-tower-beta_<version>_amd64.deb.manifest.json --key ~/RBSB-Release-Key/release-key.enc.pem --trust ~/RBSB-Release-Key/trust.json
   ```
   Check that the version, the package SHA-256 and the commit shown match the build report
   James verified. Then type `yes` and your passphrase.
3. The tool writes `….manifest.json.sig` and checks it. To double-check:
   ```bash
   python3 -I rbsb-release verify rbsb-tower-beta_<version>_amd64.deb.manifest.json --trust ~/RBSB-Release-Key/trust.json
   ```
4. The three files (package, description, `.sig`) go to testers through the private channel
   (PKG4, still a pending decision). In the game, **Updates → Install from File** checks them
   again. The root helper checks them a third time, independently, before `apt` installs
   anything.

---

## 5. Backup, recovery, rotation and revocation

**Validity is by beta number, not by date.**
- A key is valid from its first beta (`valid_from`).
- A **retired** key is valid only below its `valid_before` beta. This is how a key "expires".
- A **revoked** key is never valid.

The game, the root helper and this tool apply the same rule.

### The key file is lost, damaged or the computer is replaced (passphrase known)
1. Copy the folder back from a USB stick.
2. Run `check-key` on it. It must print your key id.

Nothing else changes.

### Planned rotation (a new key, nothing exposed)
1. Make key B in a **new** folder:
   ```bash
   python3 -I rbsb-release keygen ~/RBSB-Release-Key-B
   ```
2. Choose N, the first beta key B will sign, and write the new trust file:
   ```bash
   python3 -I rbsb-release trust-rotate ~/RBSB-Release-Key/trust.json ~/RBSB-Release-Key-B/release-key.pub.pem N ~/RBSB-Release-Key-B/trust.json
   ```
   In the new trust file, key A stays valid for betas below N and key B is valid from N.
3. Beta N-1, still signed with key A, is built with that new trust file. Installed games then
   learn key B before they need it.
4. From beta N on, sign with key B and `--trust ~/RBSB-Release-Key-B/trust.json`. Key A cannot
   sign beta N or later; the tool, the game and the helper all refuse it.
5. Keep key A's backups until no installed copy is older than beta N-1, then destroy them.

### Forgotten passphrase, or every copy lost
The key can no longer sign. Installed games then cannot accept updates through **Install from
File** (they only trust that key). Recovery is the one-time manual route (SAFE-UPDATES-DESIGN §5.6):
1. Make a new key (§3).
2. Claude builds the next beta trusting it.
3. You check that build's SHA-256 against James's verified value.
4. Install it by hand once:
   ```bash
   sudo apt install ./rbsb-tower-beta_<version>_amd64.deb
   ```
From then on, in-game updates work again with the new key.

### The key and passphrase may be known to someone else
For example, the computer was stolen while unlocked, or someone saw the passphrase.
1. Treat it as lost: follow the steps above with a new key.
2. Revoke the old key in the new build's trust file:
   ```bash
   python3 -I rbsb-release trust-revoke ~/RBSB-Release-Key/trust.json <OLD_KEY_ID> <new-folder>/trust-revoked.json
   ```
   Then rotate to the new key on top of that file.
3. Tell James and testers.

**Honest limits:**
- Until each tester has installed the new build, someone holding both the old key and its
  passphrase could sign an update their copy would accept.
- To install such an update they would still need a tester to choose the file in the game and
  enter the administrator password.
- Revocation reaches a computer only when it installs a build that carries it.
- If the key file alone is lost (on a USB stick, without the passphrase), it is protected by the
  passphrase and 600,000 PBKDF2 rounds. Still rotate as a precaution.

---

## 6. What is tested (tools/tests/test_release_key.sh: 79 checks, run in CI on four systems)

**Positive:**
- The key is made encrypted (AES-256-CBC, PBKDF2-HMAC-SHA256, 600,000 rounds), RSA-3072, with
  folder `0700` and file `0600`; only the public key is exported.
- The key id equals the game's.
- The trust file is byte-identical to the game tool's (`tools/package/trust_file.gd`).
- The game reads rotated and revoked trust files with the expected validity.
- A signature verifies with OpenSSL, with `rbsb-release verify` (package included) and with the
  game's own verifier.
- A retired key may still sign inside its validity, and the new key signs after rotation.
- On a real terminal: the passphrase is asked twice without echo, a mismatch is refused with
  nothing written, and signing needs `yes`.
- `self-test` passes.

**Negative** (each: exit 1, a clear reason, no `.sig` and no temporary file left):
- Passphrase and key: wrong passphrase; wrong key; a key not in the trust file.
- The package: modified (byte appended, or one bit flipped at the same size); missing; a beta3
  package renamed as beta2 with the description rewritten to match.
- The description: not canonical.
- Key validity: a retired key past its validity; a revoked key.
- Unsafe key files: unencrypted, readable by others, reached through a symbolic link.
- Process: OpenSSL failing mid-signing; no confirmation; an existing signature (never
  overwritten).
- keygen refuses an existing folder, a short passphrase, or reading a passphrase from stdin.
- Passphrase limits:
  - 512 bytes is accepted, and the same passphrase with only its last byte changed is refused, so
    nothing is truncated;
  - 513 bytes is refused at keygen (also on a real terminal) and at check-key;
  - multibyte: 256 two-byte letters are accepted, and a different last letter is refused;
    257 letters making 513 bytes, or 171 three-byte characters, are refused (bytes are counted);
  - descriptor input with a second line, or 5,000 bytes, is refused;
  - no final newline, or a Windows line ending, is accepted.
- A description changed while the confirmation waits is refused, with nothing written.
- OpenSSL's own arguments are logged to show that signing, the check after signing and `verify`
  all read the private copy, never the user's file.
- `verify` refuses a description changed after signing, the wrong trust file, or a changed
  package.

**Secrets:** while a key is made and a release signed, every process's arguments and environment
are sampled hundreds of times. The passphrase never appears there, nor in the output, nor in any
written file.

**Mutations:** sixteen deliberate weakenings of the tool were each caught:
- retired key allowed;
- package hash unchecked;
- readable key allowed;
- unencrypted key allowed;
- passphrase passed as an argument;
- wrong key not compared;
- weak PBKDF2;
- rotation off by one;
- signature written in place;
- no confirmation;
- the terminal length check removed;
- both length checks removed;
- only the first line of descriptor input taken;
- characters counted instead of bytes;
- signing reading the user's path;
- `verify` reading the user's path.

**End to end:** CI's PKG3 inputs are signed with this tool and an encrypted key. The root helper
then installs, refuses tampering, replays and downgrades on Ubuntu 22.04/24.04 and the Mint 21/22
images.

**Not yet tested on Shano's computer:** the whole procedure in §3–§4 on Linux Mint 22.3, and
the real polkit prompt and restart (PKG3).

Python cannot reliably erase the passphrase from memory. The process is short-lived and exits
straight after use.

Created By Shane BlackbuRn
