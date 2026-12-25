# Safe beta updates: design proposal (Beta 2 roadmap stage 6)

Created By Shane BlackbuRn

**Status:** design only, revision 2. It is for Shano's review and explicit approval before any
implementation. Nothing here has been built, published, installed or run as an update, and no code
exists for it.

**Sources:**
- owner requirement 8027620091;
- James's P3.2 sign-off 8052315933;
- James's design review of revision 1, 8052513162 (seven required revisions; see §15);
- BETA2-ROADMAP.md stage 6.

Decisions that need Shano are marked **[Dn]** and collected in §13, each with a recommendation.

Wording used throughout:
- **"Must"** marks an acceptance criterion for the implementation.
- **"Assumption"** marks a condition the design relies on but cannot enforce.

## 1. Goals and non-goals

**Goals**
- Shano updates the game he is already playing to a newer **approved** beta, without starting his
  tower again, moving folders or recreating his desktop shortcut or icon.
- Before a new version can open his saves and settings, they are backed up and the backup is
  verified. No original is ever deleted or silently overwritten, and no timeline of progress is
  ever lost without his choice.
- An update is authenticated against a trust root that does not depend on whichever game version
  is active, and nothing from it runs before it has been verified.
- Activation and rollback are a **crash-durable transaction** over the binary and the data: after
  any interruption, the result is a verified compatible pair, never a mixture.
- Rollback goes to a **compatible pair**, checked with the real old reader where one exists, even
  after a newer version has migrated and saved.
- No root and no system-wide install: everything stays in Shano's home folder.
- Offline play is never affected, and an **offline route** works with no network at all.
- Nothing is applied without Shano's explicit approval of that exact release and that exact save
  plan.

**Non-goals (this stage)**
- Automatic or silent updates; background services.
- Delta patches: every update is a whole, verified build.
- Converting a newer save down to an older format.
- Other platforms or packaging systems (Windows, Flatpak, Snap, AppImage, apt).
- Publishing a release: each one still needs Shano's approval under CLAUDE.md.
- Any network feature before separate approval (SU5, §14).

## 2. What exists today

| Area | Today |
|---|---|
| Distribution | `tools/package.sh` makes a **reproducible** `RBSB-Tower-<ver>-<candidate>-<commit>-linux-x86_64.tar.gz` (fixed order, owners and times) and `SHA256SUMS.txt`. Anyone can rebuild an archive from its commit and get the same bytes, which §5.5 uses for independent verification. |
| Install | No installer: extract and run `RBSB-Tower.x86_64` plus `RBSB-Tower.pck`. Shano plays the `eaaffed7d29f` P3.1 test candidate from Downloads, through a desktop shortcut. |
| Menu entry | `install-desktop-entry.sh` writes `~/.local/share/applications/rbsb-tower.desktop` for **that** folder (marked `X-RBSB-Tower-Entry=1`). |
| Game data | `$XDG_DATA_HOME/RBSB-Tower/` (default `~/.local/share/RBSB-Tower/`). It holds `saves/slot_N.rbsbsave`, `.bak`, `.tmp` (an interrupted save, ignored), `slot_N.v7-K.rbsbsave` (verified pre-format-8 copies, never deleted) and `settings.cfg`. |
| Save safety | Atomic write with read-back. Full validation before restoring. Older schemas are upgraded in memory and written only when the player saves. A newer schema is refused ("made by a newer version") and the file left untouched. Formats in use: **7** (eaaffed and current) and **8** (current, only while a lift stands in a lobby). |
| Settings | `settings.cfg` key/values. Bad values fall back to defaults, and unknown keys are **dropped** when a version saves settings. |
| Old-build checks | U3c drove the real eaaffed executable to load format-7 saves and to refuse format 8 cleanly. §6.3 builds on this. |
| Network | None. |

## 3. Threat, failure and environment model

**Protected against**
- Damaged, truncated or oversized downloads.
- Tampering in transit or at rest in staging.
- Wrong artifacts: another platform, a PR or workflow build, an unapproved candidate.
- **Replay** of a genuine older release, including after a rollback.
- Malicious manifests: duplicate keys, unexpected fields or paths, oversized values.
- Malicious archives: absolute paths, `..`, links, devices, PAX or long-name headers, duplicates,
  sparse files, decompression bombs.
- Disk full or failed writes at every step.
- Power loss or a kill at every step.
- A second launcher, or an update during play.
- A new build that crashes, hangs or exits early.
- A new build that wrote data before failing.

**Not protected against (stated plainly)**
- Malware already running as Shano's user. It can change anything in his home folder.
- A signing key that is stolen and used before Shano notices. Detection and recovery are in §5.6;
  prevention is key custody (D2).
- The legacy eaaffed binary run **directly** from Downloads. It knows nothing of this design, so
  it cannot take part in locking (§9.2).

**Environment assumptions** (checked where possible, otherwise documented)
- Local POSIX filesystem: ext4, btrfs or xfs.
  - `fsync` on a file and on its directory makes a completed `rename` durable.
  - `rename` within one filesystem is atomic.
  - The launcher **refuses** to install onto, or snapshot onto, a filesystem reported as NFS, CIFS,
    FUSE, tmpfs or overlay (`stat -f -c %T`), and explains why.
- Tools present on stock Linux Mint 22: coreutils (`sync` with file and directory arguments, `stat`,
  `df`, `sha256sum`), util-linux `flock`, bash, and `/proc`. **No new dependency.** SU1 must check
  each on a clean Mint 22 image and record the versions.
- Clock: timestamps are labels only. No decision depends on wall-clock time apart from the health
  timeout, which uses a monotonic clock.

## 4. Components and layout (user-owned, no root) **[D1]**

### 4.1 Three separated parts

| Part | Role | Replaced how |
|---|---|---|
| **Launcher shim** `launcher/rbsb-tower` (≈40 lines of bash) | The stable path that the menu entry and shortcut run. It takes the session lock (§9.1), then `exec`s the current updater. Contains no trust logic. | Only by the bootstrap installer, or by a signed updater release (§4.3). |
| **Updater** `trust/updater/<id>/` (an exported Godot 4.7.2 headless build containing **only** updater code: no game code, no saves logic beyond the read-only classifier, §6.3) | The **trust anchor**, independent of the active game version. It verifies signatures and manifests, extracts archives with its own strict reader, runs the transaction journal, snapshots and restores, launches the game and performs health checks. It still works when no game version starts and after rolling back to eaaffed. | Only through a signed manifest that names a new updater. Activated by the same journaled transaction, with the previous updater kept (§4.3). |
| **Game versions** `versions/<id>/` | Immutable, read-only, verified folders. A game version never verifies, activates or rolls back anything; it only asks the updater (§9.1). | Never modified; new versions are added beside them. |

Why a separate Godot updater rather than a script calling `openssl`:
- It needs no new dependency: Godot's `Crypto` provides RSA-SHA256 verification and signing,
  SHA-256 and gzip decompression with a size bound.
- It can be tested with the existing suite.
- The alternative is recorded as **[D9]**.

### 4.2 Layout

```
<install root> = ~/.local/share/rbsb-tower-app/             (D1)
  launcher/rbsb-tower                 stable shim (menu entry and shortcut target)
  launcher/rbsb-tower.svg             stable icon path
  trust/trust.json                    trust state (§5.3): keys, highest sequence, verified releases
  trust/trust.json.prev               previous trust state (for journal recovery only)
  trust/updater/<id>/                 updater builds; trust/updater/current -> <id>, previous -> <id>
  versions/<id>/                      verified game versions (read-only)
  versions/legacy-eaaffed7d29f/       imported, verified copy of Shano's current build (§10)
  current -> versions/<id>            active game version
  previous -> versions/<id>           last known-good before current
  state/lock                          session lock (§9.1)
  state/journal/                      write-ahead journal (§8)
  state/consent/<id>.json             approvals bound to digests (§7.2)
  state/staging/<random>/             exclusive staging (0700), one per operation
  state/health/                       per-attempt health tokens (§9.3)
<data root> = $XDG_DATA_HOME/RBSB-Tower/ (resolved exactly as Godot resolves it)
  saves/  settings.cfg                as today, unchanged location
  backups/<UTC>-<seq>-<reason>/       verified snapshots (§6.1), read-only, never auto-deleted
  set-aside/<UTC>-<seq>-<from-version>/   preserved timelines (§6.5), never auto-deleted
```

- Staging lives under the install root, so staging-to-`versions/` renames stay on one filesystem.
- Snapshots and set-aside live under the data root, so slot restores are same-filesystem renames.
- The two roots may be on **different filesystems**. Each is checked separately for type (§3) and
  free space (§7.4).

### 4.3 Updating the updater
- A manifest may carry a new updater build, signed like everything else.
- It is staged and verified like a game version. Before the switch, it is started in `--self-test`
  mode, which must:
  - read the current `trust.json`;
  - verify a signed test vector;
  - classify a fixture save set.
- Only then is `trust/updater/current` switched, inside the journal, with `previous` kept.
- If the new updater later fails to start, the shim falls back to `previous` (the shim's only
  logic besides locking). That fallback is tested.

## 5. Trust

### 5.1 Release source
- Updates come only from **GitHub Releases** of this repository that carry `rbsb-update.json` and
  `rbsb-update.json.sig`. PR, workflow and branch artifacts are never used.
- Publishing such a release is an act Shano approves (D7). The signature, not the hosting, is
  what the updater trusts.
- **Unsigned updates are never accepted.** There is no unsigned fallback mode, no flag and no
  setting that allows one.

### 5.2 Manifest: strict format
The manifest is **canonical JSON**: UTF-8, object keys sorted, no whitespace, no floats, integers
in signed 53-bit range, strings NFC-normalised.

The signature covers the exact bytes. The verifier must:
1. Reject the file if it is over 64 KiB, or if the signature file is not exactly one RSA-3072
   signature.
2. Verify the signature over the raw bytes, against a key in `trust.json` whose role allows it
   (§5.3). Nothing is parsed before this succeeds.
3. Parse, re-serialise canonically and require **byte equality** with the signed bytes. This
   rejects duplicate keys, alternative encodings and whitespace tricks.
4. Validate against a fixed schema for its `manifest_version`:
   - the exact key set: unknown keys are refused and missing keys refused;
   - types and ranges, with each string under a maximum length;
   - an unknown `manifest_version` is refused, with "this update needs a newer updater".

Fields of `manifest_version` 1:

| Field | Rule |
|---|---|
| `product`, `platform`, `channel` | Exactly `RBSB-Tower`, `linux-x86_64`, `beta`. |
| `version` | `^[0-9]+\.[0-9]+\.[0-9]+(-[a-z0-9.]+)?$`, at most 48 characters. |
| `build_commit` | 40 lowercase hex characters. |
| `engine` | Exactly `4.7.2-stable` until the pin changes. |
| `sequence` | Integer ≥ 1; anti-replay (§5.4). |
| `key_id` | The signing key's fingerprint, which must match the key that verified. |
| `archive` | `name` (`^[A-Za-z0-9._-]{1,128}\.tar\.gz$`), `bytes`, `sha256`, `unpacked_bytes`, `entries`. Hard caps: archive ≤ 512 MiB, unpacked ≤ 1 GiB, entries ≤ 64. |
| `top_dir` | `^[A-Za-z0-9._-]{1,128}$`. |
| `files` | Array of `{path, bytes, sha256, mode}`. `path` matches `^[A-Za-z0-9._-]{1,96}$` (flat, no `/`), with no duplicates even when case is ignored. `mode` ∈ {`0644`, `0755`}. The game files must be present, and `RBSB-Tower.x86_64` is the only `0755` game file. |
| `saves` | `reads`: the exact formats and feature constraints this version can open (e.g. `{"7":[], "8":["shaft_in_lobby"], "9":["shaft_in_room"]}`; format 9 is proposed in RETROFIT-PROPOSAL.md). `writes`: the formats it may write. `check_save_mode`: whether the build supports the read-only `--check-save` (§6.3). |
| `updater` | Optional: the same file description for a new updater build (§4.3). |
| `rotation` | Optional: a key rotation statement (§5.3). |
| `legacy_builds` | Bootstrap manifest only: file hashes of imported legacy builds (§10). |
| `notes` | Plain text, at most 4,000 characters, no control characters except newline. Shown in a plain `Label` with no BBCode or links. |

### 5.3 Trust state, independent of the active version
`trust/trust.json` belongs to the updater, not to any game version. It is versioned and written
only through the journal (§8). It holds:
- **Keys:** each with `key_id` (the SHA-256 of the public key's DER), the public key, role
  (`release`), status (`active`, `retired` or `revoked`) and the sequence from which it is valid.
- **`highest_accepted_sequence`:** the replay floor (§5.4).
- **`verified_releases`:** for every release ever verified, its sequence, version, manifest digest,
  archive digest, install folder and status (`installed`, `removed` or `refused-health` with a
  count).
- **History of trust changes:** each rotation or manual re-establishment, with fingerprints.

**Rotation:**
- A rotation statement names the new key and the old key's status, and the sequence from which
  the new key is valid.
- It is accepted only if signed by the **current active key** and also by the **new key** (proof
  that the new key's holder can sign).
- It is applied in the same transaction as the release that carries it.
- After rotation, the old key cannot sign anything with a sequence ≥ the rotation point.

### 5.4 Anti-replay and reactivation
- A **new** update is accepted only if `sequence > highest_accepted_sequence`.
- The floor rises when a release is **accepted for staging**, never when it is activated. It never
  goes down, including on rollback, journal recovery or reinstalling an updater.
  - The floor is stored only in `trust.json`.
  - Journal recovery may restore `trust.json.prev` only when the transaction that changed it did
    not commit (§8). The floor in a committed state is never lowered.
- **Switching between installed verified versions** (rollback, or going forward again) is not an
  update. It is allowed for any `verified_releases` entry with status `installed`, after
  re-verifying that folder's files against the recorded manifest (§7.5). It does not change the
  floor.
- **Reactivating a removed release** (its folder deleted to save space) is allowed only for
  exactly the same manifest digest and archive digest recorded in `verified_releases`. This is the
  only case where a sequence ≤ floor is accepted, and the dialog says "reinstall of 0.2.0-beta2,
  verified earlier". Any other lower or equal sequence is refused as a replay.

### 5.5 First trust: bootstrap package, key fingerprint and legacy build
The first install has no earlier trust, so it is anchored **outside the package itself**, before
anything is extracted or run:

1. **Key creation by Shano (D2).**
   - Shano runs the signing tool (`rbsb-sign`, §11) on his own machine. It generates the
     RSA-3072 key there and prints its fingerprint.
   - The private key never leaves his machine (or his USB stick). It is never pasted into chat,
     CI, GitHub secrets or a PR.
   - Shano posts **only the fingerprint** on PR #3 himself.
   - James confirms on PR #3 that the fingerprint compiled into the reviewed updater build is the
     one Shano posted.
2. **Bootstrap package verification before extraction.**
   - The bootstrap archive is reproducible. James rebuilds it independently from the reviewed
     commit with the pinned tools and posts the SHA-256 he obtained.
   - Shano runs `sha256sum` on the **downloaded archive, before extracting it**, and compares it
     with James's independently posted value, **not** with a checksum shipped beside the archive.
   - A mismatch: stop, do not extract.
   - The bootstrap README (also posted on PR #3) gives exactly these two commands.
3. **Installer integrity after extraction.**
   - The installer re-checks every extracted file against a signed bootstrap manifest. That
     manifest is signed by Shano's key and its fingerprint matches step 1.
   - It also contains `legacy_builds`: the SHA-256 of every file of the eaaffed7d29f candidate.
     These values must also equal the ones posted on PR #2 / PR #3 when that candidate was
     delivered; James cross-checks them during review.
4. **Legacy import (D6).**
   - The eaaffed folder is **copied**, never moved. Each copied file is verified against
     `legacy_builds` **before** the copy is made executable, and before the copy is ever run.
   - The original in Downloads is not touched. A mismatch refuses the import, says which file
     differs, and continues the install without a legacy rollback target, after Shano confirms.
   - The imported legacy build never verifies anything; the updater does that for every version.

### 5.6 Lost or compromised key: manual trust re-establishment
This is never an ordinary update and never an offline install with a checksum from the same
release.

- **Lost key** (no compromise suspected) and **compromised key** both follow this procedure:
  1. Shano runs `rbsb-tower --trust-reset` from a terminal. The updater stops offering or
     accepting any update until the procedure ends; play and rollback still work.
  2. Shano generates a new key on his machine and posts the new fingerprint on PR #3 (or the issue
     tracker), as in §5.5. James confirms it independently.
  3. Shano types or pastes the **new fingerprint** at the prompt. It must match the public key in
     a new trust package.
  4. That trust package is a reproducible updater build. Its archive SHA-256 is verified **before
     extraction** against James's independently posted value, exactly like bootstrap.
  5. The old key is marked `revoked` in `trust.json`. A revoked key's signatures are refused,
     including on releases already downloaded but not yet activated.
  6. Installed versions already verified stay switchable. Their files are re-verified against
     their recorded hashes, which does not depend on the old key.
- If compromise is suspected, Shano can also mark the key revoked at once with
  `rbsb-tower --revoke-key <fingerprint>`, which blocks all updates until a reset.

### 5.7 Signing release manifests
- Only on Shano's machine, with `rbsb-sign` (the updater build in a signing mode). The private key
  is read from a path he gives.
- It shows the manifest summary (version, sequence, archive SHA-256) and asks him to confirm
  before signing.
- Neither CI nor Claude ever signs.

## 6. Saves and settings

### 6.1 The protected set
For each slot N, the protected set is:
- `slot_N.rbsbsave`, `slot_N.rbsbsave.bak` and `slot_N.rbsbsave.tmp` (if present);
- every `slot_N.v7-K.rbsbsave` and `slot_N.pre-<F>-K.rbsbsave`;
- plus `settings.cfg`.

Unknown files in `saves/` are copied too and reported, never interpreted.

### 6.2 Snapshots
A snapshot is taken before:
- the first start of every newly activated version;
- every rollback or version switch;
- every restore;
- recovery from a failed start.

To take one:
1. Copy the whole protected set into `backups/<UTC>-<seq>-<reason>.tmp/`.
2. `fsync` each file, then compare each copy with its original by SHA-256 and size.
3. Write `snapshot.json`, which records:
   - for each file: path, size, SHA-256, save format and schema read from the header without
     loading, and validity according to §6.3;
   - the active version and the operation;
   - `fsync` it.
4. Rename the folder to its final name and `fsync` the parent. Then mark the folder and its files
   read-only.
5. Any mismatch, failed write or lack of space **aborts the operation before anything else
   changes**. The partial `.tmp` snapshot is removed, and both version and data stay as they were.
6. Retention: snapshots are never deleted automatically (D5). Shano can delete chosen snapshots in
   the Versions & backups dialog, after confirmation; the newest snapshot for each version cannot
   be deleted there.

### 6.3 Compatibility: the real old reader
A format number alone is not enough; compatibility means the target version can **actually open**
the file. For each candidate target version, every slot file is classified:

- **Target builds made with or after the updater** support `--check-save <file>`, which
  `manifest.saves.check_save_mode` declares. This is a headless, read-only mode of the real game
  that runs the full load validation and prints `ok <format> <tower day/time>` or
  `refused <reason>`.
  - The updater runs it on a **copy** of the file, in a throwaway `XDG_DATA_HOME` and working
    folder, so the real data cannot be written.
  - It runs with a time limit, and the process is killed if it hangs.
- **The legacy eaaffed build** has no such mode. For it the updater uses a **frozen classifier**:
  a copy of eaaffed's own save validation code (`SaveCodec` at `eaaffed7d29f`), built into the
  updater, read-only.
  - It is accepted only if a **corpus-agreement test** shows it gives exactly the same
    ok/refused verdict as the real eaaffed executable. The executable is driven as in U3c, with
    every fixture in the corpus: formats 1–8, tampered, truncated, overlap, mid-journey and
    oversized.
  - Any disagreement fails the build.
- The result per file is **openable**, **refused (reason)** or **unreadable**. Nothing is written
  during classification.

### 6.4 Migration
- A newer version upgrades older saves **in memory** and writes them only when the player saves,
  as today.
- Before the first write of a higher format into a slot, the version copies the existing file to
  `slot_N.pre-<F>-K.rbsbsave`, reads it back and compares it byte for byte. If that fails, the save
  is refused and the slot left untouched. (This generalises U3's `.v7-K` rule; existing `.v7-K`
  files keep their names and meaning.)
- The original is therefore never replaced or deleted by migration. It remains in the snapshot and
  in the per-slot copy.
- An unsupported migration is refused with the reason, the slot is untouched, and rollback is
  offered.

### 6.5 Rollback and switch plan: every slot, both timelines
Before any switch to an older (or other) version, the updater builds a **save plan**. It is shown
to Shano and bound to his consent (§7.2).

The plan has one row per slot and per file category, with the tower's day and time where readable.
It compares:
- **C**, the current files;
- **S**, the snapshot taken just before the version being left first ran;
- the classification of each against the **target** version.

| Situation (per slot) | Plan |
|---|---|
| C openable by target | Keep C (newer progress kept). |
| C not openable, and S openable | Move C to `set-aside/` and restore S. Shown as "restore day 12 14:05 (before 0.2.0-beta2); newer day 19 kept aside". |
| C not openable, and no openable S (slot created in the newer version) | Move C to `set-aside/`; the slot is empty in the target. Shown as "new tower made in 0.2.0-beta2 kept aside; it opens again after updating". |
| Slot existed in S but deleted in the newer version | Ask: restore S into the slot, or leave it empty (S stays in the snapshot). Default: leave empty. |
| C corrupt / unreadable | Leave it untouched in place, and report it. Offer S as "restore from backup" only if Shano chooses. |
| `.bak`, `.tmp`, `.v7-K`, `pre-<F>-K` | `.bak` follows its slot's decision: set aside with C, or restored from S. `.tmp` is always set aside. The `.v7-K` and `pre-<F>-K` copies are never moved or deleted. |

**Timelines:**
- Set-aside folders are named `<UTC>-<seq>-from-<version>-<short digest>`. They are never
  overwritten or deleted automatically.
- **Successive upgrades and rollbacks** add new snapshots and set-aside folders. The plan always
  compares against the snapshot that belongs to the version being left.
- **Re-updating after a rollback**, when both timelines have progress (the old version advanced
  the restored S into C′, and set-aside holds the newer C):
  - Shano chooses per slot which tower to open, or puts the newer one in a free slot.
  - The other is set aside again.
  - Nothing is overwritten silently.

**Settings:**
- On a switch to an older version, `settings.cfg` is restored from S when S is openable by the
  target. The current settings, including keys the older version does not know, are kept in the
  set-aside folder.
- Going forward, the current settings are kept and the newer version reads them with defaults.

**Executing the plan:**
- Execution is a journaled transaction (§8).
- A fresh pre-operation snapshot is taken first, so a kill mid-way through the slots can always
  be completed or undone.
- The **same plan logic** is used by manual rollback, automatic fallback after a failed start
  (§9.3) and the terminal recovery commands. Fallback never skips classification.

### 6.6 Owner data is never a development target
- All development and acceptance tests use fixtures and **copies** in sandboxes (§12).
- Shano's physical save is used only in the final owner acceptance (stage 8 of the Beta 2 roadmap),
  after SU1–SU4 and SU6 pass and with his explicit consent. Even then, it goes through a verified
  snapshot first.

## 7. Update flow

### 7.1 Sources
- **Offline (complete first):** Menu > Updates… > **Install from file…**, or
  `rbsb-tower --install-file <archive> <manifest> <sig>`.
- **Online (SU5, later, separate approval):** Check now, which downloads the same three files from
  the GitHub release.
- Both feed the identical verification, consent and activation path.

### 7.2 Consent bound to exact digests
There are two approvals:

1. **Install this release.** The dialog shows:
   - version, sequence, notes (plain text);
   - the archive and manifest SHA-256 (shortened, with a "show full" option);
   - the space needed on each filesystem;
   - the save plan summary.

   Approving writes `state/consent/<id>.json` through the journal. The record holds the manifest
   digest, archive digest, version, sequence, `key_id`, the save-plan digest (a hash of the
   ordered plan rows and the hashes of the input files) and a random consent id.
2. **Restart into it** (or "next time I start"). This confirms the same consent id.

**Immediately before switching**, the updater re-verifies:
- the signature;
- the manifest schema, platform, channel and engine;
- the sequence against the floor (or the reactivation rule);
- every staged file's hash, size and mode, and a **complete, exact file set** with no extra files;
- the consent record's digests.

It also recomputes the save plan from the current files. If anything differs, it does not
continue: for example, if Shano played and saved after approving, the plan digest changes and he
is asked again with the new plan.

### 7.3 Safe extraction (own strict reader; `tar` is not used)
The release archive must be a **restricted format**, enforced at packaging and at extraction:
- gzip containing a POSIX **ustar** archive;
- one directory entry (`top_dir/`), then regular files only, in manifest order;
- no PAX, GNU long-name or long-link headers, no sparse entries.

`tools/package.sh` will switch to `--format=ustar` for update archives. All names are short, so
this is possible; the reproducibility tests cover it.

The updater's reader (GDScript, SU1):
1. Checks the archive's size and SHA-256 against the manifest **before decompressing**.
2. Decompresses with a hard output limit equal to `manifest.archive.unpacked_bytes`, which is
   itself capped at 1 GiB. Exceeding the limit is a failure.
3. Parses 512-byte headers strictly:
   - valid checksum, ustar magic and version;
   - type `5` only for the first entry, `0` for the rest;
   - ASCII names matching the manifest regex, with no control characters;
   - name = `top_dir/` + a manifest path, each manifest path exactly once, in order;
   - `size` equal to the manifest bytes;
   - no prefix field, no link name;
   - zero padding verified;
   - two terminating zero blocks and nothing after them except zero padding.
4. Counts entries (≤ 64) and actual written bytes, and fails at the first excess.
5. Writes each file **itself** into the exclusive staging folder:
   - the folder is `mkdir`ed with a random name and mode `0700`, and fails if it already exists;
   - files are created with no-follow, exclusive semantics;
   - the mode comes from the manifest, not from the header;
   - owner and timestamps from the archive are ignored.
6. Hashes every file as written, `fsync`s it, `fsync`s the folder, and compares the hashes with the
   manifest.
7. Makes the folder read-only, then journals a rename to `versions/<id>`.

Any failure deletes the staging folder and changes nothing else (fail closed).

### 7.4 Free space, per real filesystem
Before staging, the updater resolves each target to its real filesystem (`stat -f`, `df` on the
path), honouring `XDG_DATA_HOME` and bind mounts. It requires, **per filesystem**:

- **Install root:** archive (online route) + unpacked bytes + 10 % (minimum 64 MiB margin).
- **Data root:** the protected set's size × 2 (the snapshot plus a pre-operation snapshot) +
  64 MiB.
- **Applications folder:** 1 MiB.

If two targets share a filesystem, their needs are added. Space is checked again at each later
boundary (before the snapshot, before the switch), and real write failures are handled anyway,
because a free-space check is only advisory (§8.3).

### 7.5 Switching to an installed version
1. Re-verify the folder's files against its `verified_releases` record, with no network and no
   signature needed.
2. Build the save plan (§6.5) and obtain consent.
3. Take a snapshot and run the journaled switch.
4. The floor is not changed.

## 8. Crash-durable transaction protocol

### 8.1 Journal
`state/journal/` holds one transaction at a time, guarded by the session lock.

A transaction is a numbered list of **idempotent steps**, each with a defined **undo**. Records are
appended to `journal.log` in the form `seq step state digest`, where state is `intent`, `done` or
`undone`.

Durability rule (write-ahead):
- write the `intent` record and `fsync` the log;
- perform the step;
- `fsync` the affected files and the parent folders;
- write the `done` record and `fsync` the log.

A transaction ends with a `commit` record, `fsync`ed, after which only clean-up steps may run.

Steps used:
- `stage-verified`;
- `snapshot`;
- `consent-recorded`;
- `trust-write`: write `trust.json.new`, `fsync`, keep `.prev`, rename, `fsync` the folder;
- `set-aside`: rename within the data root;
- `restore-slot`: copy S to `slot_N.rbsbsave.restore`, `fsync`, verify the hash, rename over the
  slot, `fsync` the folder;
- `settings-restore`;
- `switch-current`, `switch-previous`, `switch-updater`: create a new symlink, then `rename -T`,
  then `fsync` the folder;
- `desktop-entry`: write a temporary file, `fsync`, rename, keeping a backup of the old entry;
- `icon`;
- `commit`;
- `cleanup`.

### 8.2 Recovery, which the updater runs before anything else on every start
- **No `commit`:** undo every `done` or `intent` step in reverse order. Each undo is idempotent,
  checks the hashes it expects, and is itself journaled. The result is the exact pre-transaction
  pair: binary, data, trust state, desktop entry.
- **`commit` present:** finish any `cleanup` steps.
- **Validation of the result**, either way:
  - `current` must point at a verified version (its file hashes are checked);
  - every slot must be classified openable or set aside for that version;
  - `trust.json` must parse and verify.

  If validation fails, the updater does not start the game. It shows (in its own window) what it
  found, and offers the terminal commands `--list`, `--rollback` and `--restore`.
- Recovery never starts a game on a mixture. If it cannot prove a compatible pair, it stops and
  says so.

### 8.3 Write failures
- Every write, `fsync`, rename and copy result is checked.
- `ENOSPC`, `EIO` and permission errors at any step trigger the undo path, as a kill would.
- The tests inject failures at **every step** (§12, T4).

### 8.4 First install
The bootstrap installer uses the same journal, with an empty starting state. Undo removes only
what it created: the install root, the shortcut and menu-entry changes (restored from their
backups), and the icon. It never touches the data root, apart from the read-only first snapshot,
which it keeps.

### 8.5 Failed start: data verification before fallback (§9.3)
- After a failed start, the updater compares the data root with the snapshot taken just before the
  attempt (by hashes).
- If nothing changed, the message says "Your saves and settings were checked and are unchanged" —
  only because the check proved it.
- If anything changed, the failed attempt's files are moved to `set-aside/` and the save plan
  (§6.5) is applied for the fallback version. The message lists exactly what was set aside and
  restored.

## 9. Locking, processes and health

### 9.1 One lock owner for the whole session
- The shim opens `state/lock` on fd 9 and runs `flock -n 9`. If that fails: "RBSB-Tower is already
  running (or an update is in progress)". The shim then `exec`s the updater, which inherits fd 9.
- The lock is held **continuously** across:
  - recovery;
  - the game session (the game is a child process and inherits fd 9, so the lock survives even if
    the updater were killed);
  - activation, the snapshot and the restart into the new version.

  It is never released between "game exits" and "new version starts", so there is no window for
  a second launcher.
- The **game never takes or releases the lock** and never activates anything. Its Updates dialog
  verifies and stages in an exclusive staging folder (under the session lock it already runs
  inside). To ask for activation, rollback or a restore, it writes a request
  `state/requests/<consent id>.json` naming the consent id, then exits with a dedicated exit code.
  The updater treats the request as untrusted input, and re-verifies everything (§7.2).

### 9.2 Legacy and direct binaries
- Builds that predate the updater, and any binary started directly from its folder, bypass the
  shim and cannot take part in locking. The design **does not promise** universal locking.
- Before any activation, rollback, restore or snapshot, the updater scans `/proc` for processes
  owned by Shano's user whose `exe` is any `RBSB-Tower.x86_64` (including the Downloads build), apart
  from its own child. If any are running it refuses: "Close RBSB-Tower (started from <path>) first."
- **Before migration**, the bootstrap asks Shano to close any running RBSB-Tower, and checks this
  the same way.
- With consent (D4), the shortcut and menu entry are repointed to the shim. If Shano declines, the
  old shortcut keeps starting the legacy build directly, and the installer says plainly that this
  build is then outside the update and lock protection.
- The Downloads folder and the original shortcut file are never changed without consent. A backup
  of the original shortcut is kept.

### 9.3 Health handshake
- For each start attempt, the updater:
  - creates a fresh random 128-bit token;
  - deletes everything in `state/health/`;
  - starts the game in its own **process group**, with `RBSB_HEALTH_TOKEN` and the
    `--health-file state/health/<token>` arguments.
- The game writes the token to that file **after** its main menu is shown and its settings and
  save folder have been read. A marker from an earlier attempt can never satisfy a new attempt.
- Outcomes:

| Observation | Meaning | Action |
|---|---|---|
| Token file appears within the timeout | Healthy | Record the version healthy for this digest; the transaction commits. |
| Game exits before the token, with a "user quit" status written to the health file (window closed during loading) | User quit | Not a failure. No fallback; the transaction commits. |
| Game exits before the token, crashing or with an error code | Start failure | Terminate the group (it is already gone), then verify data and fall back (§8.5). |
| No token by the timeout and the process is alive | Hang or slow start | SIGTERM the process group, wait 10 s, SIGKILL, confirm the group is gone through `/proc`, then verify data and fall back. |

- **Timeout [D8]:** 60 s for the first start of a version. The fallback version then offers:
  - "Try again with a 3-minute wait";
  - "Stay on <previous>";
  - after **three** failures for the same digest, the version is marked `refused-health` and no
    longer offered; Shano can still choose it explicitly.
- Health is checked only on the first start after an activation. Later starts are ordinary.

## 10. Moving Shano's current setup (bootstrap; only after SU1–SU4 + SU6 and Shano's approval)
1. Shano verifies the bootstrap archive **before extracting it** (§5.5).
2. He extracts it and runs `./install.sh`. No sudo; each step is explained, with a confirmation.
3. It checks the install and data filesystems (§3), the free space (§7.4), and that no RBSB-Tower
   is running (§9.2).
4. In one journaled transaction (§8.4) it:
   - installs the updater (with the fingerprint shown) and the new version;
   - imports the verified legacy copy (§5.5 step 4);
   - takes the first snapshot of the data root;
   - writes `trust.json`, with the floor set to the bootstrap sequence;
   - writes the shim and icon;
   - with consent, repoints the menu entry and Shano's desktop shortcut (backups kept).
5. It starts the new version through the shim, with the health check.

His format-7 saves are opened by the new version (which reads formats ≤ 8). Rolling back to the
legacy build uses the frozen classifier and the plan in §6.5.

**Adopting the test-profile save (James 8052927803).** Since 25 December Shano has also played a
copy of his tower in `b39304010d76`, in an isolated test profile (its own `XDG_DATA_HOME`). The
bootstrap must not silently fall back to his older tower:
- It detects candidate data roots: the normal one and any test profiles he points it at. It shows
  each slot's tower day and time, the game version that saved it and its format.
- Shano chooses **per slot** which tower to adopt into the managed data root. The default is the
  newest tower day where both copies are the same tower; otherwise nothing is chosen until he
  picks.
- **Both** roots are snapshotted (verified, read-only) before anything is copied. The slots not
  adopted are kept in `set-aside/`, so either timeline can be restored later through §6.5.
- The adopted test-profile slots are format 7 or 8, both readable by the new version. Rolling back
  to `eaaffed` restores the format-7 snapshot for any format-8 slot, as in §6.5.
- Neither source folder is changed: test profiles and the normal data root stay as they were.
- Tests: T13 adds adopting a newer test-profile copy over an older normal root, a mixed per-slot
  choice, and refusing to proceed without a choice when the towers differ.

## 11. Tools and dependencies
- **`rbsb-sign`** (the updater build in a signing mode, run only on Shano's machine): it generates
  the key, signs manifests and prints fingerprints. It uses Godot `Crypto`, so the signing machine
  needs no `openssl`.
- **Runtime:** bash, coreutils, util-linux `flock` and `/proc`, all on stock Mint, plus the Godot
  4.7.2 updater build. **No new dependency or licence.** Godot's MIT licence is already in
  THIRD-PARTY-NOTICES.
- **Packaging:** update archives switch to ustar (§7.3). Manifests are written by a new
  `tools/make-manifest`; signing is never done in CI.

## 12. Acceptance tests (sandboxed; copies only)
**Ground rules for every test:**
- `HOME` and `XDG_DATA_HOME` point into a throwaway folder; saves are fixture copies.
- Keys are **generated per test run**. The real key never appears in the repository, CI or logs.
- Network tests (SU5 only) use a local fixture server. No test contacts GitHub.

| # | Area | Cases (each must fail closed, with the right message and no change) |
|---|---|---|
| T1 | Signature and trust | Bit flip in manifest, signature or archive; wrong key; retired or revoked key; `key_id` mismatch; rotation signed by the old key only, by the new key only, or by both (accepted); manifest from before rotation signed with the old key; trust reset requires the matching fingerprint; legacy import with one altered file. |
| T2 | Manifest strictness | Duplicate key; unknown key; missing key; non-canonical whitespace or order; float; oversized string or file; unknown `manifest_version`; bad regex paths (`/`, `..`, control characters, case-duplicate); notes containing BBCode or a URL shown literally. |
| T3 | Archive attacks | Absolute path; `..`; symlink; hard link; device or FIFO; PAX header; GNU long name; sparse entry; duplicate entry; entry not in manifest; missing entry; wrong order; size mismatch; trailing data; bad header checksum; decompression bomb past `unpacked_bytes`; more than 64 entries; pre-existing staging folder. |
| T4 | Transaction durability | Kill at every journal step; **injected write failure (`ENOSPC`, `EIO`) at every step** through the I/O layer; a real small filesystem (loop or quota, on the CI runner) full at download, unpack, snapshot, restore and switch. After each: recovery gives the exact pre- or post-transaction pair, verified. |
| T5 | Free space | Separate install and data filesystems (`XDG_DATA_HOME` on another mount): each short in turn; the shared-filesystem sum; an unsupported filesystem type refused. |
| T6 | Anti-replay | Equal or lower sequence refused; rollback then replay of the newer release with a **different** digest refused; exact reactivation of a removed release (same digests) accepted; floor unchanged after rollback, journal recovery and updater reinstall. |
| T7 | Consent binding | Approve, then change the staged file, the manifest or the slot contents (play and save): activation refuses and asks again; a forged request file without a consent record is refused. |
| T8 | Saves, real reader | Frozen-classifier **corpus agreement with the real eaaffed executable** (formats 1–8, tampered, truncated, overlap, mid-journey); `--check-save` on copies never writes (watched with inotify and hashes); hang in `--check-save` killed. |
| T9 | Save plans | Every row of §6.5: new slot only in the newer version; slot deleted in the newer version; corrupt slot; `.bak`/`.tmp`/`.v7-K`/`pre-F-K` handling; three successive upgrades and rollbacks; both timelines with progress on re-update (no silent overwrite); settings restored, newer settings kept aside. |
| T10 | Interrupted restore | Kill and inject failure between and within slot restores of a three-slot plan; recovery completes or undoes to a verified state. |
| T11 | Health | Healthy; crash before the token; early exit with an error; user quit during loading; hang (killed, group gone); slow start that succeeds in a retry; stale token from an earlier attempt ignored; data written before the failure is detected, set aside and restored; three failures mark the digest. |
| T12 | Locking | Second shim refused; lock held across exit, activation and restart (a second shim racing the restart is refused); legacy binary running from another folder blocks activation; the game cannot activate without exiting through the updater. |
| T13 | First install and legacy | Bootstrap with and without a legacy folder; legacy hash mismatch; declined shortcut consent (original untouched, warning shown); kill at every bootstrap step leaves the home folder as before (apart from the kept snapshot). |
| T14 | Updater update | New updater self-test pass and fail; shim fallback to the previous updater. |
| T15 | Desktop | The menu entry and shortcut point at the shim across two updates and a rollback; the icon path is stable; a foreign `.desktop` file is never changed. |
| T16 | Offline and network | The whole flow through Install from file with networking disabled; normal play with no network at every stage; with default settings, **zero network requests** at start (SU5). |
| T17 | End to end (SU6) | Real eaaffed build to the new build on **copies** of a large populated tower with mid-journey passengers, three slots, `.bak` files and settings; state equal after migration; continuing a day after save and load equals continuing directly; rollback to legacy with the save plan; screenshots and a clip. Software renderer here; Shano's machine for final acceptance. |

## 13. Decisions for Shano

| # | Decision | Recommendation |
|---|---|---|
| D1 | Install root | `~/.local/share/rbsb-tower-app/`; data stays in `$XDG_DATA_HOME/RBSB-Tower/`. |
| D2 | Authenticity | **Signatures mandatory, with no unsigned mode** (James). RSA-3072 key generated and kept offline by Shano; only the fingerprint is posted; CI and Claude never sign. |
| D3 | Network | Deferred to SU5 with separate approval. If approved: manual Check now, optional start check off by default. |
| D4 | Desktop shortcut | Repoint the menu entry and Shano's desktop shortcut to the shim only with his consent, keeping backups. Downloads stays untouched. |
| D5 | Backup retention | Keep all snapshots and set-aside timelines. Manual deletion with confirmation; the newest snapshot per version is protected. |
| D6 | Legacy rollback | Import a verified copy of eaaffed (hashes signed and cross-checked against the PR record). |
| D7 | Release channel | GitHub pre-releases `beta-<n>`, each approved by Shano and signed by him. |
| D8 | Health timeout | 60 s first attempt, a 3-minute retry offered, three failures retire the digest. |
| D9 | Trust-anchor implementation | A separate Godot updater build (no new dependency). The alternative is a bash plus `openssl` verifier: smaller, but it adds a runtime tool dependency and a second code base. |

## 14. Stages (each: tests first; James's QA; no owner data)

| Stage | Content | Depends on | Owner data? |
|---|---|---|---|
| SU1 | Manifest schema and canonical check, signing tool, verifier, trust state, rotation and anti-replay, strict ustar reader, `package.sh` ustar switch; tests T1–T3, T6. | — | No |
| SU2 | Snapshots, protected set, `--check-save`, frozen eaaffed classifier and corpus agreement, save plans, set-aside, restore transactions; tests T8–T10. | SU1 | No |
| SU3 | Journal and recovery, shim and lock, activation and switch, health handshake, updater self-update; tests T4, T5, T11, T12, T14. Activation runs **only against sandbox fixtures** and needs SU2's snapshots and plans. | SU1, SU2 | No |
| SU4 | Updates dialog with Install from file and Versions & backups; bootstrap installer with legacy import and desktop handling; tests T7, T13, T15, T16 (offline). | SU1–SU3 | No |
| SU6 | End-to-end offline acceptance T17 on copies; evidence; James's QA. | SU1–SU4 | No |
| — | **Owner bootstrap** on Shano's machine (§10), with his explicit approval. | SU1–SU4, SU6 | Yes, with consent |
| SU5 | Optional later: online Check now and download (fixture-server tests, T16 network part). **Needs separate network approval.** | SU4 | No |

Nothing in this document authorises implementation, release, tag, merge, installation or an actual
update.

## 15. Revision 2 changes (James's review 8052513162)

| Review point | Where addressed |
|---|---|
| 1. Trust root, recovery, legacy rollback | §4.1 separate updater as trust anchor, independent of game versions and working when none starts; §5.3 trust state outside versions; §5.5 fingerprint posted by Shano, confirmed independently; bootstrap archive verified **before extraction** against James's independent reproducible rebuild; legacy hashes signed and cross-checked; §5.6 manual trust re-establishment, separate from updates; §5.1 unsigned updates never accepted. |
| 2. Anti-replay and exact approvals | §5.4 persistent floor that never drops on rollback or recovery; switching installed versions and exact-digest reactivation; §7.2 consent bound to manifest, archive and save-plan digests, everything re-verified before switching; §5.2 canonical JSON, exact schema, limits, duplicates rejected; notes as plain text. |
| 3. Safe extraction and bounds | §7.3 restricted ustar, own strict parser (no `tar`, no human listing), bounded decompression, entry and byte counts, canonical names, exclusive `0700` staging, modes from the manifest, fail closed; §11 no new dependencies; T2–T3 in SU1. |
| 4. Crash-durable transaction | §8 write-ahead journal with `fsync` ordering, undo for every step, covering trust, data, binaries, desktop and first install; §8.5 data verified before claiming "unchanged"; §6.5 interrupted multi-slot restore; §7.4 per-filesystem space; §3 filesystem assumptions and refusals; T4–T5, T10. |
| 5. Real save compatibility | §6.3 real reader (`--check-save`) for new builds, and a frozen eaaffed classifier proven against the real executable; §6.1 full protected set; §6.5 new, deleted and corrupt slots, successive rollbacks, both-timeline conflicts, settings; same logic for fallback and the command line; §6.6 owner save never a development target. |
| 6. Lock and health | §9.1 single lock owner across the whole session and restart; the game only requests; §9.2 legacy and direct binaries detected, no universal-locking promise; §9.3 fresh per-attempt token, process-group termination, user quit vs failure, timeout, retry UX; T11–T12. |
| 7. Stage dependencies and owner protection | §14 SU3 activation sandbox-only and after SU2; owner bootstrap only after SU1–SU4 + SU6; SU5 separate approval; new tests T6, T7, T10–T13; Downloads and shortcuts untouched without consent; private key never in chat or CI. |
