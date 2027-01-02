# Safe beta updates: design proposal (Beta 2 roadmap stage 6)

Created By Shane BlackbuRn

**Status:** design only, revision 3. It is for Shano's review and explicit approval before any
implementation. Nothing here has been built, published, installed or run as an update, and no code
exists for it. Revision 3 brings the design up to Shano's real setup after U4, adds the two
transaction requirements from James's tooling reviews, and restates D1–D9 (§13) with the next gate
(§14). Changes are listed in §16.

**Sources:**
- owner requirement 8027620091;
- James's P3.2 sign-off 8052315933;
- James's design review of revision 1, 8052513162 (seven required revisions; see §15);
- James's U4 tooling reviews 8062585603 and 8063651966, and Shano's roadmap approval 8063774538
  (revision 3; see §16);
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
- No root and no system-wide install in portable mode: everything stays in Shano's home folder.
  The Debian package (§22) is a separate, explicit mode whose files only the package manager
  changes; the game itself still never runs as root.
- Offline play is never affected, and an **offline route** works with no network at all.
- Nothing is applied without Shano's explicit approval of that exact release and that exact save
  plan.

**Non-goals (this stage)**
- Automatic or silent updates; background services.
- Delta patches: every update is a whole, verified build.
- Converting a newer save down to an older format.
- Other platforms or packaging systems (Windows, Flatpak, Snap, AppImage). The Debian package
  Shano now requires at approved milestones is a separate, explicit install mode: see §22.
- Publishing a release: each one still needs Shano's approval under CLAUDE.md.
- Any network feature before separate approval (SU5, §14).

## 2. What exists today

| Area | Today |
|---|---|
| Distribution | `tools/package.sh` makes a **reproducible** `RBSB-Tower-<ver>-<candidate>-<commit>-linux-x86_64.tar.gz` (fixed order, owners and times) and `SHA256SUMS.txt`. Anyone can rebuild an archive from its commit and get the same bytes, which §5.5 uses for independent verification. |
| Install | No installer: extract and run `RBSB-Tower.x86_64` plus `RBSB-Tower.pck`. **Shano's active build is the U4 candidate `6526a9b8ce24`** (8063111851), extracted into its own folder; he keeps his RBSB-Tower files organised under `~/Downloads/RBSB-Tower`. He starts it with `play-test-profile.sh` from **his own desktop launcher**, which has a **custom icon** and the **NVIDIA PRIME offload** prefix (`env __NV_PRIME_RENDER_OFFLOAD=1 __GLX_VENDOR_LIBRARY_NAME=nvidia …`). Earlier builds (`b393040`, `eaaffed7d29f`) are still on his disk. |
| Menu entry | `install-desktop-entry.sh` writes `~/.local/share/applications/rbsb-tower.desktop` for **that** folder (marked `X-RBSB-Tower-Entry=1`). |
| Game data | `$XDG_DATA_HOME/RBSB-Tower/` (default `~/.local/share/RBSB-Tower/`). It holds `saves/slot_N.rbsbsave`, `.bak`, `.tmp` (an interrupted save, ignored), `slot_N.v7-K.rbsbsave` and `slot_N.pre-9-K.rbsbsave` (verified pre-upgrade copies, never deleted) and `settings.cfg`. **Shano's current tower is not there:** `play-test-profile.sh` sets `XDG_DATA_HOME` to the build's own `test-profile/`, so it lives in `<6526a9b folder>/test-profile/RBSB-Tower/`. An older tower may still be in the normal location. |
| Save safety | Atomic write with read-back. Full validation before restoring. Older schemas are upgraded in memory and written only when the player saves. A newer schema is refused ("made by a newer version") and the file left untouched. Formats in use: **7**, **8** (a lift standing in a lobby, from U3) and **9** (a lift through a café, office or flat, from U4). 6526a9b reads 1–9; b393040 reads up to 8; eaaffed reads up to 7. |
| Settings | `settings.cfg` key/values. Bad values fall back to defaults, and unknown keys are **dropped** when a version saves settings. |
| Old-build checks | U3c drove the real eaaffed executable to load format-7 saves and refuse format 8. The U4 rehearsals drove the real b393040 executable to load its own tower and refuse format 9 without changing the file. **6526a9b has a read-only reader**, `-- --save-info=FILE`, using the game's own loader (§6.3). |
| Upgrade tools in the package | `find-my-saves.sh`, `backup-my-saves.sh --from`, `copy-saves-to-test-profile.sh --from` and `install-desktop-entry.sh --test-profile --nvidia-offload` (U4, reviewed in 8062585603 and 8063651966). They are manual helpers, not the updater; §8.6 lists what the updater must do better. |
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
- Legacy builds (6526a9b and earlier) run **directly** from their folders, or through their own
  `play-test-profile.sh`. They know nothing of this design, so they cannot take part in locking
  (§9.2).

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
| **Updater** `trust/updater/<id>/` (an exported Godot 4.7.2 headless build containing **only** updater code: no game code, no saves logic beyond the read-only classifier, §6.3) | The **trust anchor**, independent of the active game version. It verifies signatures and manifests, extracts archives with its own strict reader, runs the transaction journal, snapshots and restores, launches the game and performs health checks. It still works when no game version starts and after rolling back to the legacy build. | Only through a signed manifest that names a new updater. Activated by the same journaled transaction, with the previous updater kept (§4.3). |
| **Game versions** `versions/<id>/` | Immutable, read-only, verified folders. A game version never verifies, activates or rolls back anything; it only asks the updater (§9.1). | Never modified; new versions are added beside them. |

Why a separate Godot updater rather than a script calling `openssl`:
- It needs no new dependency: Godot's `Crypto` provides RSA-SHA256 verification and signing,
  SHA-256 and gzip decompression with a size bound.
- It can be tested with the existing suite.
- The alternative is recorded as **[D9]**.

### 4.2 Layout

```
<install root> = (D1) option A ~/.local/share/rbsb-tower-app/
                       option B ~/Downloads/RBSB-Tower/managed/app/
  launcher/rbsb-tower                 stable shim (menu entry and shortcut target)
  launcher/rbsb-tower.svg             stable icon path
  trust/trust.json                    trust state (§5.3): keys, highest sequence, verified releases
  trust/trust.json.prev               previous trust state (for journal recovery only)
  trust/updater/<id>/                 updater builds; trust/updater/current -> <id>, previous -> <id>
  versions/<id>/                      verified game versions (read-only)
  versions/legacy-6526a9b8ce24/       imported, verified copy of Shano's active build (§10)
  current -> versions/<id>            active game version
  previous -> versions/<id>           last known-good before current
  state/lock                          session lock (§9.1)
  state/journal/                      write-ahead journal (§8)
  state/consent/<id>.json             approvals bound to digests (§7.2)
  state/staging/<random>/             exclusive staging (0700), one per operation
  state/health/                       per-attempt health tokens (§9.3)
<data root> = (D1) option A $XDG_DATA_HOME/RBSB-Tower/ (resolved exactly as Godot resolves it)
                    option B ~/Downloads/RBSB-Tower/managed/data/RBSB-Tower/ (the shim sets
                             XDG_DATA_HOME, as play-test-profile.sh does today)
  saves/  settings.cfg                as the game writes them
  backups/<UTC>-<seq>-<reason>/       verified snapshots (§6.1), read-only, never auto-deleted
  set-aside/<UTC>-<seq>-<from-version>/   preserved timelines (§6.5), never auto-deleted
```

**D1 options (Shano chooses; nothing existing is moved either way):**
- **Option A, standard:** the Linux convention. Hidden from casual browsing, unaffected by tidying
  Downloads.
- **Option B, Shano's preference (8063651966):** everything in one visible place he already uses.
  The installer creates `~/Downloads/RBSB-Tower/managed/` and **refuses if that folder already
  exists and is not empty**. Nothing else under `~/Downloads/RBSB-Tower` (his existing builds,
  their test profiles, his icon) is touched, moved or adopted without a per-item choice (§10).
  Risks, stated plainly: Downloads is a folder people clean out, and a file manager or a cleanup
  tool can delete it. The installer adds a `README-DO-NOT-DELETE.txt` and the updater refuses to
  run, rather than reinstalling, if `managed/` is partly missing (§8.2 validation).
- Both options pass the same filesystem checks (§3) and tests (T5, T13).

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
The manifest is **canonical JSON**: printable ASCII only, object keys sorted, no whitespace, no
floats, integers in signed 53-bit range, only `\"`, `\\` and `\n` escapes. *(Revision 5: ASCII-only
replaces "NFC-normalised"; an ASCII text has one normal form, and Godot has no NFC routine.)*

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
| `archive` | `name` (`^[A-Za-z0-9._-]{1,128}\.tar\.gz$`), `bytes`, `sha256`, `tar_bytes` (the exact decompressed ustar stream, headers, padding and end blocks included, padded to 10,240-byte records), `payload_bytes` (the sum of the file sizes), `entries` (files + 1). Hard caps: archive ≤ 512 MiB, tar stream ≤ 1 GiB, entries ≤ 64. *(Revision 5: `unpacked_bytes` was split into `tar_bytes` and `payload_bytes`.)* |
| `top_dir` | `^[A-Za-z0-9._-]{1,128}$`. |
| `files` | Array of `{path, bytes, sha256, mode}`, sorted by path. `path` matches `^[A-Za-z0-9._-]{1,96}$` (flat, no `/`), is not `.` or `..`, has no duplicates even when case is ignored, and `top_dir/path` fits a 99-character ustar name. `mode` ∈ {`0644`, `0755`}. `RBSB-Tower.x86_64` (0755) and `RBSB-Tower.pck` (0644) must be present. `0755` is allowed only for the executable and `.sh` helper scripts, which the updater never runs. |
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
   - It also contains `legacy_builds`: the SHA-256 of every file of the **6526a9b8ce24** candidate
     (pck `a323a505…`, executable `d9f79ab8…`, scripts and notes). These must equal the values
     posted on PR #3 and printed by CI runs 51762365751 (6526a9b) and 51769022353 (60dde78, same
     game files). James cross-checks them during review. Older builds (b393040, eaaffed) are added
     only if Shano wants them as rollback targets (D6).
4. **Legacy import (D6).**
   - Shano names the 6526a9b folder (the installer lists candidates with the same discovery as
     `find-my-saves.sh`, but never picks one itself). The folder is **copied**, never moved. Each
     copied file is verified against `legacy_builds` **before** the copy is made executable, and
     before the copy is ever run.
   - Its `test-profile/` is **data, not part of the build**: it is snapshotted and adopted per
     slot (§10), never copied into `versions/`.
   - The original folder is not touched. A mismatch refuses the import, says which file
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
- **The active legacy build 6526a9b already has a real reader:** `-- --save-info=FILE` runs the
  game's own loader and prints `slot_N.rbsbsave: OK - Day …, $…, … rooms, … people, format F` or
  `NOT READABLE - <reason>`. The updater uses it like `--check-save`: on a **copy**, with a
  throwaway `XDG_DATA_HOME` and `HOME`, under a time limit.
  - Measured on the real 6526a9b binary (25 Dec): the save file is never changed, **but the
    engine writes `RBSB-Tower/logs/godot.log` into whatever data folder it is given**. Running it
    without a throwaway `XDG_DATA_HOME` would write into the real data root. The throwaway folder
    is therefore a must, and T8 checks it with inotify and hashes.
  - The corpus-agreement test (below) is run against `--save-info` too: its verdict must equal
    the real game's Load result for every fixture.
- **Older legacy builds (b393040, eaaffed)** have no such mode. If Shano wants either as a
  rollback target (D6), the updater uses a **frozen classifier**:
  a copy of that build's own save validation code (`SaveCodec` at its commit), built into the
  updater, read-only.
  - It is accepted only if a **corpus-agreement test** shows it gives exactly the same
    ok/refused verdict as that real executable. The executable is driven as in U3c and the U4
    rehearsals, with every fixture in the corpus: formats 1–9, tampered, truncated, overlap,
    mid-journey and oversized.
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
2. Decompresses as a stream (`StreamPeerGZIP`) with a hard output limit of
   `manifest.archive.tar_bytes`, itself capped at 1 GiB. Exceeding the limit is a failure, and so
   is any input left after the gzip stream ends. **`PackedByteArray.decompress_dynamic` is not
   used: on Godot 4.7.2 it never returns when bytes or a second member follow the gzip stream
   (measured, revision 5).**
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

### 8.6 Replacing files and choosing sources (James 8062585603, 8063651966)
The U4 helper scripts showed two weaknesses that the updater must not repeat.

**Replacing existing files (slots, settings, a destination folder):**
1. **Stage first:** copy the replacement into a new, exclusive staging folder on the same
   filesystem (`mkdir` with a random name, mode 0700; fail if it exists), `fsync` it, and compare
   every file with its source by SHA-256 and size. Nothing existing has been touched yet.
2. **Then set aside:** move the current files to a **unique** set-aside name
   (`<UTC>-<seq>-<random>`), created with a no-replace rename (`renameat2` `RENAME_NOREPLACE`, or
   an exclusive `mkdir` followed by per-file renames into it). A name collision is an error,
   never an overwrite or a nesting.
3. **Then place:** rename the staged copy into place with a no-replace rename, `fsync` the
   parent, and verify the hashes at the final path.
4. Each of steps 1–3 is a journaled step with an undo (§8.1). A kill or a write failure at any
   point leaves either the old files in place or the new files in place, with the set-aside
   copy intact, and recovery says which.
5. **Concurrency** is handled by the session lock and the `/proc` process scan (§9.1, §9.2), not
   by checking whether a path exists just before a rename. A path check is only a sanity check.

**Choosing the source (discovery is an aid, not authority):**
- Discovery lists every data root it can find, with each slot's tower day and time, balance,
  format and save time (read with §6.3). It also reports what each RBSB-Tower launcher starts.
- The launcher report must model what the launcher really does. In particular,
  `play-test-profile.sh` **exports its own** `XDG_DATA_HOME`, so an `XDG_DATA_HOME=` in the
  shortcut's `env` prefix does not decide where that launcher's saves are. The U4 helper
  `find-my-saves.sh` currently reports such an env value as the destination; the updater must not.
  It must also handle `env` prefixes, quoting and escapes as the Desktop Entry Specification
  defines them.
- **Shano's explicit choice of source folder and his confirmation of each slot's day and balance
  are authoritative.** With more than one candidate and no choice, nothing proceeds.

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
- **Repointing keeps Shano's own choices (D4):** his custom icon (its `Icon=` value, and a
  verified copy of the icon file in `launcher/` if it is a file path) and his **NVIDIA PRIME
  offload** prefix (`env __NV_PRIME_RENDER_OFFLOAD=1 __GLX_VENDOR_LIBRARY_NAME=nvidia`). The new
  `Exec` is that same prefix followed by the shim. The shim passes the environment on to the
  updater and the game unchanged. The installer shows the old and new `Exec` and `Icon` lines
  before asking.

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

His saves (formats 7–9 today) are opened by the new version. Rolling back to the 6526a9b legacy
build classifies each slot with its own `--save-info` (§6.3) and applies the plan in §6.5.

**Adopting the tower from the candidate's test profile (James 8052927803, 8063651966).** Shano's
current tower lives in `<6526a9b folder>/test-profile/RBSB-Tower/`, not in the normal data root.
The bootstrap must not silently fall back to an older tower:
- It lists candidate data roots with §8.6 discovery: the normal one, the test profile of every
  build folder it finds (including under `~/Downloads/RBSB-Tower`), and any folder Shano names.
  Each slot shows its tower day and time, balance, format and the build that wrote it.
- Shano chooses the source folder and confirms **per slot** which tower to adopt into the managed
  data root. There is no default when towers differ; nothing proceeds until he picks.
- **Every source root is snapshotted** (verified, read-only) before anything is copied. Slots not
  adopted are kept in `set-aside/`, so either timeline can be restored later through §6.5.
- The adopted slots are copied with §8.6 (stage, verify, place), never moved.
- Neither source folder is changed: the test profile, the 6526a9b folder, the normal data root,
  his desktop launcher (unless he consents, §9.2) and his icon stay as they were.
- Tests: T13 adds adopting a test-profile tower over an older normal root, a mixed per-slot
  choice, refusing to proceed without a choice, an env-prefixed launcher with a custom icon, and
  option B with an existing non-empty `managed/` (refused).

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
| T8 | Saves, real reader | `--save-info` (6526a9b) and `--check-save` (later builds) agree with the real Load result on the corpus (formats 1–9, tampered, truncated, overlap, mid-journey); run on copies with a throwaway data root they never write to the real one (inotify and hashes; the engine log lands in the throwaway root); a hang is killed. Frozen classifiers for older builds only if D6 includes them, each with corpus agreement against its real executable. |
| T9 | Save plans | Every row of §6.5: new slot only in the newer version; slot deleted in the newer version; corrupt slot; `.bak`/`.tmp`/`.v7-K`/`pre-F-K` handling; three successive upgrades and rollbacks; both timelines with progress on re-update (no silent overwrite); settings restored, newer settings kept aside. |
| T10 | Interrupted restore | Kill and inject failure between and within slot restores of a three-slot plan; recovery completes or undoes to a verified state. |
| T11 | Health | Healthy; crash before the token; early exit with an error; user quit during loading; hang (killed, group gone); slow start that succeeds in a retry; stale token from an earlier attempt ignored; data written before the failure is detected, set aside and restored; three failures mark the digest. |
| T12 | Locking | Second shim refused; lock held across exit, activation and restart (a second shim racing the restart is refused); legacy binary running from another folder blocks activation; the game cannot activate without exiting through the updater. |
| T13 | First install and legacy | Bootstrap with and without a legacy folder; legacy hash mismatch; the 6526a9b layout (tower in its test profile, a stale normal root, an env-prefixed launcher with a custom icon); declined shortcut consent (original untouched, warning shown); option B with an existing non-empty `managed/` refused; kill at every bootstrap step leaves the home folder as before (apart from the kept snapshot). |
| T14 | Updater update | New updater self-test pass and fail; shim fallback to the previous updater. |
| T15 | Desktop | The menu entry and shortcut point at the shim across two updates and a rollback; the icon path is stable; **a custom icon and the NVIDIA offload prefix are kept** and decoded correctly by `desktop-file-validate`; a foreign `.desktop` file is never changed. |
| T18 | Replacing and discovery (§8.6) | Kill and injected failure before, between and after stage, set-aside and place, for slots, settings and a destination folder; a pre-existing set-aside name; an existing empty destination; a file where a folder should be; a second writer appearing mid-operation is caught by the lock or the process scan; a launcher with `env XDG_DATA_HOME=…` before `play-test-profile.sh` is reported as opening the test profile. |
| T16 | Offline and network | The whole flow through Install from file with networking disabled; normal play with no network at every stage; with default settings, **zero network requests** at start (SU5). |
| T17 | End to end (SU6) | Real 6526a9b build (tower in its test profile) to the new build on **copies** of a large populated tower with mid-journey passengers, three slots, `.bak` files and settings; state equal after migration; continuing a day after save and load equals continuing directly; rollback to legacy with the save plan; screenshots and a clip. Software renderer here; Shano's machine for final acceptance. |

## 13. Decisions for Shano

Revision 3 restates every decision for his real setup. "Recommended" is Claude's recommendation;
Shano decides. No decision here installs, moves, signs or publishes anything by itself.

**Decided (26 Dec 2026): Shano accepted all nine recommendations** ("Accept all D1 to D9", in
conversation, after James's review 8074288188). James's refinements are part of the decisions:
- **D1 (B):** a prominent warning, and a separate verified backup kept **outside** `managed/` and
  outside Downloads before anything is adopted.
- **D4:** repointing happens only after Shano consents to the actual, verified switch.
- **D5:** storage warnings are shown when backups grow large.
- **D9:** valid only while the primitives it relies on are demonstrated (§14.3).

The decisions approve the design direction. They do not authorise any key generation, signing,
install, migration, shortcut change, online update, tag, merge or release.

| # | Decision | Options | Recommendation |
|---|---|---|---|
| D1 | Where the managed game lives | A: `~/.local/share/rbsb-tower-app/` with data in `~/.local/share/RBSB-Tower/`. B: `~/Downloads/RBSB-Tower/managed/` (app and data side by side, in the folder he already uses). | **B, as Shano prefers**, created fresh, refused if not empty, nothing existing moved, a do-not-delete note. A if he would rather keep Downloads free to tidy. |
| D2 | Authenticity | Signatures mandatory (no unsigned mode). | RSA-3072 key generated and kept offline by Shano with `rbsb-sign`; only the fingerprint posted; CI and Claude never sign. |
| D3 | Network | Deferred to SU5, which needs separate approval. | Keep deferred. If approved later: a manual "Check now" only, off at start by default. |
| D4 | Desktop launcher | Repoint his own launcher and the menu entry to the stable shim, or leave them. | Repoint **only with consent**, keeping his custom icon and NVIDIA offload prefix, with backups of the originals; his current 6526a9b launcher keeps working until then. |
| D5 | Backup retention | Keep everything, or prune. | Keep all snapshots and set-aside timelines; manual deletion with confirmation; the newest snapshot per version is protected. |
| D6 | Legacy rollback targets | 6526a9b only, or also b393040 / eaaffed. | **6526a9b only** (it has a real reader). Add older builds only if he wants them; each then needs a frozen classifier proven against its executable. |
| D7 | Release channel | GitHub pre-releases, or files handed over by hand. | GitHub pre-releases `beta-<n>`, each approved and signed by Shano; Install from file always works offline. |
| D8 | Health timeout | Seconds to wait for a first start. | 60 s first attempt; a 3-minute retry offered; three failures retire that digest. |
| D9 | Trust-anchor implementation | A separate Godot updater build, or a bash + `openssl` verifier. | **Godot updater**: no new dependency, tested with the existing suite. The bash option is smaller but adds a runtime tool and a second code base. |

## 14. Stages (each: tests first; James's QA; no owner data)

| Stage | Content | Depends on | Owner data? |
|---|---|---|---|
| SU1 | Manifest schema and canonical check, signing tool, verifier, trust state, rotation and anti-replay, strict ustar reader, `package.sh` ustar switch; tests T1–T3, T6. | — | No |
| SU2 | Snapshots, protected set, `--check-save` and the 6526a9b `--save-info` reader with corpus agreement (frozen classifiers only for builds D6 adds), §8.6 replace-and-set-aside steps, save plans, set-aside, restore transactions; tests T8–T10, T18. | SU1 | No |
| SU3 | Journal and recovery, shim and lock, activation and switch, health handshake, updater self-update; tests T4, T5, T11, T12, T14. Activation runs **only against sandbox fixtures** and needs SU2's snapshots and plans. | SU1, SU2 | No |
| SU4 | Updates dialog with Install from file and Versions & backups; bootstrap installer with legacy import and desktop handling; tests T7, T13, T15, T16 (offline). | SU1–SU3 | No |
| SU6 | End-to-end offline acceptance T17 on copies; evidence; James's QA. | SU1–SU4 | No |
| — | **Owner bootstrap** on Shano's machine (§10), with his explicit approval. | SU1–SU4, SU6 | Yes, with consent |
| SU5 | Optional later: online Check now and download (fixture-server tests, T16 network part). **Needs separate network approval.** | SU4 | No |

### 14.1 The next gate: SU1 (trust and packaging core), proposed

- **Entry criteria:** Shano's answers to D2, D7 and D9 (they shape SU1); D1, D4 and D6 are needed
  by SU4 but are asked now so the design can be finalised; James reviews revision 3.
- **Scope:** manifest schema with canonical-JSON checking; the `rbsb-sign` signing tool (test
  keys only in CI); signature verification; `trust.json` with rotation and the anti-replay floor;
  the strict ustar reader; `package.sh` producing ustar archives plus a manifest. No updater UI,
  no activation, nothing that touches a real home folder.
- **Exit evidence:** T1, T2, T3 and T6 written first and failing, then passing; full suite and
  CI on the exact commit; a ustar package reproduced byte for byte; tools checked on a clean Mint
  22 image where available (otherwise stated as not yet checked).
- **Not included:** any key generation on Shano's machine, any signing of a real release, any
  install. Those come only at the owner bootstrap, with his approval.

### 14.2 Alongside: measurement-only scaling probes (large-tower stage 0)
Approved as measurement only (8063651966, 8063774538): headless probes of tick time, routing and
reachability cost, save size and memory at 2× and 4× today's room and people counts, on
synthetic fixtures, plus the existing rendering benchmark in software (clearly labelled not GPU
evidence). No game change, no plot change. The results feed T1 and the large-tower stage A
proposal (LARGE-TOWER-REQUIREMENTS.md).

### 14.3 SU1 specifics (James 8074288188 (a)–(d))

**(a) No circular first trust; key custody.**
- Before Shano generates a real key, the exact signing tool (`rbsb-sign`) is verified
  independently:
  - James rebuilds it reproducibly from the reviewed commit and posts its SHA-256;
  - Shano checks the downloaded tool against James's value, as in §5.5 step 2;
  - only then does he run it.
- Until that owner bootstrap, every key is a per-run CI or test key, created in a throwaway
  folder and deleted at the end.
- **Closed by Option A (8196930430), pending James's review of the tool:** `tools/release/rbsb-release`
  (a Python file driving the system OpenSSL; guide `docs/RELEASE-SIGNING.md`) makes the key as
  encrypted PKCS#8 (AES-256-CBC, PBKDF2-HMAC-SHA256, 600,000 rounds). The passphrase reaches OpenSSL
  only through a pipe, never in arguments, environment, output or files; the unencrypted key exists
  only in the pipe between `genpkey` and `pkcs8`. The "encryption method" finding below is settled
  by this. `tools/su1/rbsb_sign.gd` stays a test-keys-only tool.
- **Custody:**
  - The private key is generated on Shano's machine into a folder only he can read (mode 0700,
    key file 0600). It is never typed, pasted, uploaded or put in CI.
  - `rbsb-sign` writes it **encrypted with a passphrase** that Shano chooses. Godot `Crypto`
    has no passphrase-encrypted PEM writer, so the encryption method is an SU1 finding to settle
    before the bootstrap; no unencrypted key is ever written to his disk without his choice.
  - He keeps an encrypted offline backup on a USB stick, plus a written recovery note.
  - Losing the key is handled by §5.6 (manual trust re-establishment), not by any online
    service.

**(b) Replay floor, staging and activation.** One persisted record per accepted release in
`trust.json`: `{sequence, manifest_sha256, archive_sha256, key_id, state}` with `state` one of
`staged`, `active`, `retired`, `cancelled`.
- **Accepting a manifest for staging** raises the floor to its sequence and records it as
  `staged`, in one journaled `trust-write`.
- **Activation** accepts exactly that record: same sequence and **same digests**. Any other
  manifest with an equal or lower sequence is refused, including one signed after a key
  rotation.
- **Cancelled or failed activation** marks the record `cancelled`. The floor never drops. The
  same exact release (same digests) can be activated again; a different digest at that sequence
  never can.
- **Crash or retry:** recovery (§8.2) finds either the old trust state or the new one, never a
  mixture. A `staged` record whose staging folder is gone is shown as "download again". The
  same digests verify again.
- Rotation records the new key with the sequence at which it starts. A manifest older than that
  sequence must be signed by the key valid at its sequence.
- Tests T6 and T7 cover each row.

**(c) Path components and byte counts.**
- Every path component, `top_dir` included, must match the name rule **and** must not be `.` or
  `..`; an empty component (`//`) is refused. The rule is enforced on the manifest **and** on
  every archive header, independently.
- Byte counts are kept separate:
  - `archive_bytes`: the `.tar.gz` file;
  - `tar_bytes`: the exact decompressed tar stream, including headers, padding and the two
    end blocks. This is the decompression bound;
  - `payload_bytes`: the sum of the file sizes.

  Each is checked exactly. Tests T2 and T3 include `.`, `..` and `a//b` in both places, and a
  tar whose payload fits while its stream is larger.

**(d) Vetted primitives, demonstrated.** `tools/su1/primitives_check.sh` (run in CI) shows the
facts at the system-call level, on the CI runner and on Ubuntu 24.04 (the base of Mint 22, with
the same coreutils 9.4 and util-linux 2.39.3 packages; **a real Mint 22 image has not been
checked yet**):

| Need | How | Shown |
|---|---|---|
| RSA-SHA256 verify and sign, SHA-256 | Godot `Crypto` / `HashingContext` (mbedTLS, bundled with the engine) | Cross-checked both ways with OpenSSL test vectors. A flipped bit and a changed message are rejected. |
| Bounded gunzip | `PackedByteArray.decompress_dynamic(cap, GZIP)` | A 2 MB bomb over a 64 KiB cap gives nothing; under the cap, exactly 2 MB. |
| Durability | coreutils `sync FILE DIR` | It issues `fsync` on the file and the folder. **Godot itself never calls fsync.** |
| No-replace rename | coreutils `mv -n -T` | It uses `renameat2(RENAME_NOREPLACE)` and exits 1 on a collision, with no nesting for folders. **Godot's `DirAccess.rename` silently replaces.** |
| Exclusive creation | `mkdir` (and `DirAccess.make_dir`, which fails if the folder exists) | `EEXIST` on an existing folder. |
| Session lock | util-linux `flock -n` on an inherited fd | A second holder is refused. |
| No-follow open | Not available in Godot | Mitigation: staging is a fresh 0700 folder; every entry is created by the updater's own reader (which never creates links); `find -type l` refuses links before reading. Same-user malware is outside the threat model (§3). |

The updater therefore calls `sync` and `mv -n -T` and checks their exit status. These come with
stock Mint, so no new runtime dependency is added. OpenSSL and strace are used **only** by this
test in CI.

### 14.4 Later clarifications (SU3–SU4), recorded now
- **§4.1 against §9.1:** the game only writes a request and exits. The updater alone verifies,
  stages and activates. The game's "Install from file" passes a path; it never stages anything
  itself.
- **Legacy health:** 6526a9b cannot write a health token. For the legacy build the health check
  is "the process stays up for the timeout, or exits normally after the user quits". It is
  marked as a weaker check in the UI, and data is verified afterwards as usual (§8.5).
- **Ready versus accepted:** the token means the main menu is up and settings and the save folder
  were read. It does **not** prove that a save loads. Save acceptance is checked separately,
  before activation (§6.3, `--check-save` / `--save-info`), and Shano's own load is the final
  acceptance.

Nothing in this document authorises implementation, release, tag, merge, installation or an actual
update.

### 14.5 SU1 as implemented (revision 5)
**Code:** `updater/` holds the classes below. It is excluded from the game's export, so the game
pack does not contain it.
- `CanonicalJson`;
- `UpdateManifest` (schema v1);
- `RsaKey` (RSA-3072 / e=65537 only, fingerprint = SHA-256 of the DER);
- `ManifestVerifier`;
- `TrustState` (keys, floor, records `staged`/`active`/`installed`/`removed`/`cancelled`,
  rotation, revoke, reset);
- `UstarReader`.

**Tools:** `tools/su1/rbsb_sign.gd` (test keys only, see §14.3 (a)), `tools/su1/make_manifest.gd`,
`tools/su1/verify_update.gd`. With `RBSB_UPDATE_SEQUENCE` and `RBSB_UPDATE_KEY_ID`,
`tools/package.sh` also writes `dist/update/` (a ustar archive and an unsigned manifest).

**Tests:**

| Test | Coverage |
|---|---|
| T2 | `test_su1_manifest` |
| T1 and T6 | `test_su1_trust` |
| T3 | `test_su1_ustar`, including an archive made by GNU tar |
| End to end | `tools/tests/test_update_package.sh`: reproducible package, test-key signing, staging equal to GNU tar's extraction, refusals |

The tests were written first and seen failing against stubs.

**Measured findings:**
- `decompress_dynamic` hangs when data follows the stream; `StreamPeerGZIP` does not.
- Godot's file open follows a dangling symlink and creates its target. The reader therefore
  checks every path for a file, folder or link before opening it.
- A 68 MB archive (60 MB at ~1000:1) streams correctly in 0.9 s.

**Not covered in SU1 (later stages):**
- legacy import with an altered file (T1's last case) belongs to bootstrap, SU4;
- journaled, crash-safe writing of `trust.json` belongs to SU2;
- encrypted owner keys and the owner bootstrap need the custody decision first;
- a check on a real Mint 22 image.

### 14.6 SU2a as implemented: journal, staging transaction, replace step (revision 6)
**Stage order.** The journal was listed under SU3, but SU2's replace and restore steps need it, and
James's SU1 review (8076232906) asked for it next. It is therefore split:
- **SU2a (this):** journal and recovery, the staging transaction, the §8.6 replace step.
- **SU2b (next):** snapshots, the protected set, `--check-save` and the 6526a9b `--save-info`
  reader, save plans, restore transactions.

**Code:**
- **`UpdaterIO`:** the only way the updater changes the disk, and every result is checked.
  - Exclusive create; links are never followed.
  - Private folders are created 0700 and their owner and mode are read back with `stat`.
  - Renames: no-replace (`mv -n -T`, the source then checked to be gone) or atomic replace.
  - `sync` for files and folders.
  - Fault injection: fail or kill at operation N, or at the first operation of a named kind.
- **`Journal`:** write-ahead log, one canonical-JSON line per record.
  - Each step writes `intent` and syncs the log and folder, then acts and syncs what it changed,
    then writes `done` and syncs.
  - The step's inputs (the new trust file, the manifest, the replacement files) are saved as
    synced payloads before its intent.
  - Recovery:
    - removes a torn last line atomically before writing anything (found by the double-kill test);
    - with no commit, undoes in reverse order, each undo recorded, so a kill during recovery is
      recovered again;
    - with a commit, completes the steps after it;
    - stops on a damaged middle record and keeps the log for inspection;
    - refuses a new transaction while an old one awaits recovery.
- **`JournalSteps`** (each idempotent, checking the hashes it expects):
  - `trust-write`: `.prev`, new file beside it, rename, folder sync;
  - `stage-verified`: the strict reader;
  - `place-version`: verify, move, verify, then 0500 and sync;
  - `move-dir`, `remove-tree`;
  - `stage-copy`, `set-aside`, `place` (§8.6).
- **`UpdateTransactions`:**
  - `stage_release`: verify, accept (floor and rotation), stage and place, all in **one**
    transaction with one trust write;
  - `cancel_release`;
  - `replace_folder` (§8.6, T18);
  - `recover`.

**Resuming and retrying (James's point 1):**
- **Signature every time:** each attempt re-verifies the signature against the keys that are not
  revoked. A staged record is never accepted on its digests alone, so there is no trust bypass.
- **A rotation is checked and applied only once,** when its release is first accepted.
  - The exact recorded release (same sequence, manifest and archive digests, and signer) carries
    the byte-identical rotation that was already applied, so it is not re-checked against the keys
    as they stand after rotation, and never applied again.
  - A different manifest at that sequence is refused (`bad_rotation`, because its signer is now
    retired, or `replay`).
  - A lower sequence is refused (`replay`, or `key_not_valid` for the new key).
- **The floor and any rotation take effect at commit and stay**, through cancellation and
  restaging. Before commit, a crash or failure rolls both back, with the trust file restored
  byte-identical.
- **When a fresh signature is required:**
  - A staged digest may resume (retry, recovery, restage after cancel) only while its signer is not
    revoked.
  - After a revocation or trust reset, the same files need a release signed by a trusted key.
- **In-band revocation removed (schema change, for review):**
  - A rotation's `old_key_status` must now be `retired`.
  - Revocation happens only through the trust reset or `--revoke-key` (§5.6). A release that
    revoked its own signer could be staged but never activated.
  - SU1 accepted `revoked` there; no SU1 test relied on it.

**Staging permissions and durability (James's point 2):**
- **The private folder comes first:**
  - The staging folder is created exclusively (refused if anything, including a dangling link, is
    there).
  - It is made 0700, and owner and mode are read back.
  - Only then is anything written. A failure at any of these steps refuses and removes the folder.
- **Every file write, mode change and sync is checked.** A short write is detected by its size.
- **Order of finishing:**
  1. files 0644/0755;
  2. re-hash;
  3. sync the files, the folder and the parent;
  4. folder 0500;
  5. sync the folder and the parent again, so the mode itself is durable.
- **Moving read-only folders:** rename(2) refuses to move a 0500 folder to a different parent for a
  normal user, because it must update `..`; root is exempt. Moves therefore make the folder 0700
  first, and placing restores 0500 and syncs.
  - **Found by running the tests as an unprivileged user (uid 65534).** As root they passed with
    or without the fix; without the fix the unprivileged run fails 4 of 7 staging tests.
- **0500 is not immutability.** The owner can still rewrite a 0644 file inside a 0500 folder (a
  test does exactly that). `UstarReader.verify_staged` therefore re-checks the exact file set, the
  modes, the sizes and the SHA-256 on every retry, and must run again before activation (SU3). A
  difference fails closed (`staged_files_changed`).
- **Limits:**
  - No claim of isolation from other programs running as the same user (§3).
  - Concurrency rests on the session lock (SU3), not on path checks.
  - Power loss with lost or reordered writes is not simulated. Durability rests on the sync
    ordering, and `tools/su1/primitives_check.sh` shows `sync` reaches fsync.

**Tests (written first; all 25 failed against stubs):**

| Test | Coverage |
|---|---|
| `test_su2_io` (6) | Exclusive 0700 folders, with owner and mode read back; dangling links refused, never followed or created; no-replace rename never overwrites or nests; injected failures, short writes and kills; sync and chmod errors reported |
| `test_su2_journal` (7) | Write-ahead order; a kill at **every** operation, then recovery, gives exactly old or new with nothing left behind; an injected failure at every operation; a kill at every recovery operation after a kill at every transaction operation (double kill); torn last record; damaged middle record; a second transaction refused while one awaits recovery |
| `test_su2_stage` (7) | Staging through the real verifier and journal boundary; a kill at every operation recovers to "not staged" (floor rolled back) or "staged", then a retry completes; an injected failure at every operation; a rotation applied exactly once through crashes, retries, cancellation and restaging; different and lower manifests refused with the trust unchanged; in-band revocation refused; tampering with a staged file detected; a revoked signer needs a fresh signature; injected chmod, sync and write failures cleaned up |
| `test_su2_replace` (5) | §8.6 / T18: a kill or failure at every operation leaves the old folder, or the new folder with the old one intact under a unique `<UTC>-<seq>-<random>` name; a set-aside collision overwrites nothing; missing, empty, file and symlink destinations |

#### 14.6.1 SU2a hardening (James's review 8077064547)
**1. Cancellation commit gap: reproduced by a new crash matrix, then fixed.** A kill at operations
25 or 26 of a cancellation left a `cancelled-…` folder behind for good.
- The commit record now lists its clean-up folders, and recovery after a commit removes them.
- Moves keep the folder's exact mode: the mode is recorded in the journal before the step, and
  both the move and its undo restore it. A cancellation rolled back at any point leaves the version
  folder sealed at 0500.
- `verify_staged(folder, manifest, sealed := true)`:
  - `sealed` (accepted, placed, retried) requires a 0500 folder;
  - transitional (inside a journaled move) accepts 0500 or 0700;
  - one `stat` call checks the owner and type of the folder and of every file (no links), then
    the modes, sizes and SHA-256.
- Tests:
  - a kill **and** an injected failure at every cancel operation, then recovery **twice**, gives
    "staged" (a sealed, verified folder) or "cancelled" (no folder anywhere);
  - the exact release then stages again;
  - missing folder, 0700 when sealed, 0755, foreign owner, changed file mode and changed content
    are each refused.

**2. Journal read and structure: validated before anything is done.**
- The log is read with the open, the length and the read all checked. A failed read, or a log that
  is a folder, is `journal_unreadable` and is kept, never taken as empty or torn.
- The whole record sequence is validated first:
  - exact record shape and types;
  - begin exactly once and first;
  - strictly increasing step numbers, with at most one open step;
  - `done` identical (step and arguments) to its open intent;
  - `undone` only before commit, once each, in reverse order;
  - commit at most once, never with an open step;
  - known steps with exact argument schemas;
  - every path clean, absolute and strictly inside the caller's roots, payloads directly inside
    the journal folder, and the commit's clean-up confined the same way.
- Tested with 23 structurally invalid logs, each refused with the trust file, the journal and the
  payloads untouched.
- **Failure reports:** a failure whose recovery could not run or finish now says recovery is
  pending and that nothing will start (`info.recovery_pending`). It never says "Nothing was
  changed". A recovery that completed a committed change says so.

**3. Filesystem boundary.**
- `rename_noreplace` refuses when the source and the destination's folder are on different devices
  (`stat %d`), because `mv` would silently copy and delete. A non-zero `mv` exit is an error even
  if the names look moved.
- `replace_folder` refuses a set-aside folder on another filesystem up front
  (`different_filesystem`).
- Tested against `/dev/shm`: refused, the source untouched, nothing copied.
- **Permissions of user data set aside are kept exactly.** A 0750 folder holding a 0640 file
  stays 0750/0640, whether it ends up set aside or rolled back in place, at every kill point.
  Before the fix it became 0700. A folder that is placed new is private (0700).

**Untested, and limits that still apply:**
- `mv` exiting non-zero after an apparent move: tested from SU2b hardening on (§14.8).
- Injected faults are not real power loss.
- The SU3 session lock and pre-launch verification remain mandatory.

### 14.7 SU2b as implemented: snapshots, save readers, plans and restores (revision 7)
Approved by Shano (8077958126) under James's SU2b scope (8077934920). Sandbox only: synthetic
fixtures in throwaway folders. Nothing reads, copies or touches Shano's real profiles, and nothing
installs or migrates.

**SU2b-0: carry-forward checks (James 8077934920).**
- The journal validator rejects:
  - a `done` record with no step open (including `n = -1`);
  - `undone` records that are not the exact reverse order of the intents;
  - commit clean-up of any folder the transaction did not itself create or move;
  - any journaled path whose folders, between the trusted root and the path, include a symlink.
  These are checked at run time and again at recovery.
- Recovery re-syncs every folder a step touched, and their parents, before it discards the
  journal. A persistent sync failure keeps the journal (`recovery_incomplete`).
- **Same filesystem:** `rename_noreplace` uses `mv -n -T --no-copy` (coreutils ≥ 9.4, on Mint 22
  and Ubuntu 24.04). Without `--no-copy` (8.32 on Mint 21 / Ubuntu 22.04) it requires the source
  and the destination folder to share a findmnt mount ID first (PKG2.2, §23.7e).
  - Measured: two bind mounts of one filesystem share a device number, and plain `mv -n` silently
    copied across them and exited 0. `--no-copy` refuses (EXDEV).
  - CI tests this with a real bind mount (`test_rename_bind_mount.sh`).
  - File types come from `stat %f` (raw mode bits), not the locale-dependent `%F`.

**SU2b-1: protected set and snapshots (§6.1, §6.2).** `SaveSnapshot`:
- **Protected set:** slots with their `.bak` and `.tmp`, the `.v7-K` and `pre-F-K` copies,
  `settings.cfg`, and unknown files (reported, never interpreted). A link, folder or special file
  refuses the snapshot.
- **Space:** checked first (data + 10% + 1 MiB).
- **Copies:**
  - each copy keeps its mode and nanosecond time;
  - each copy is verified against its original, and the original is re-checked (a writer during
    the copy gives `data_changed`);
  - `snapshot.json` records, per file, the path, category, size, SHA-256, original mode,
    nanosecond time and header status, with a digest file beside it;
  - files are made 0400 and folders 0500, then synced, then renamed no-replace from `.tmp` to the
    final name, then synced again.
- **Partial snapshots:** a partial `.tmp` is removed (`clean_partial`). Snapshots are never
  deleted automatically.
- **Names:** `<UTC>-<seq>-<reason>`, then `-2`, `-3` and so on when a snapshot (or set-aside
  folder) with that name is kept from an earlier attempt in the same second. Found by CI run
  51865531707: a restore retried at once after a failure was refused with `snapshot_exists`.
- **Tested:**
  - a kill or failure at every operation;
  - a writer during the copy;
  - tampering detected by `verify`;
  - real low space on a 1 MiB / 3 MiB tmpfs (`test_snapshot_low_space.sh`).

**SU2b-2: classification with the real readers (§6.3, T8).**
- The game has `-- --check-save=FILE`: one ASCII line from the real loader,
  `RBSB-CHECK-SAVE ok format=F day=D time=HH:MM` or `RBSB-CHECK-SAVE refused <reason>`.
  - Exit status 0 when every file is openable, 1 otherwise.
  - It never writes. An oversized file is refused without being read.
- `SaveClassifier` runs a target build on a **copy**:
  - in a fresh private throwaway folder;
  - with a cleared environment (throwaway HOME and XDG folders, `PATH=/usr/bin:/bin`, `LC_ALL=C`);
  - under `timeout -k`.
  The legacy 6526a9b build is driven through its `--save-info` (D6).
- **Statuses:**

  | Status | Meaning |
  |---|---|
  | missing | no file |
  | empty | zero bytes |
  | unsupported | header format newer than the target reads; not run |
  | openable | format and day/time |
  | damaged | the reader's reason |
  | unreadable | a link or special file, a hang, a crash, unparsable output, or a reader that changed its copy |

- **Corpus** (`SaveCorpus`, synthetic):
  - formats 1–9 (format 1 from the v0.1.0 fixture; 2–6 rebuilt as those builds wrote them);
  - a save in the middle of the morning rush;
  - saves to be refused: checksum, truncated, empty, not JSON, other format, overlapping rooms,
    newer format, oversized.
- **Agreement:** `test_save_reader_agreement.sh` (CI) rebuilds the 6526a9b executable from its
  commit and this build's executable. It classifies the whole corpus through the updater and
  compares each verdict with that build's own `SaveStore.load_slot`. Result: 17/17 for each build,
  locally and in CI run 51860795264.
- **Real data folder:** the harness's own Godot runs use a separate data folder, so the check
  that the real data folder's logs are unchanged can only fail through a reader.

**SU2b-3: save plans and restores (§6.5, T9, T10).**
- **`SavePlan`:** pure decisions over the classifications of the current files, the snapshot S,
  and (on a re-update) the set-aside copies. Every row of §6.5:
  - keep openable files;
  - restore S and set the current files aside;
  - set aside a tower made in a newer version (the slot is empty in the target);
  - ask about a slot deleted in the newer version (default: leave it empty);
  - leave corrupt files in place, restoring them only by choice;
  - `.bak` follows its slot; `.tmp` is set aside; `.v7`, `pre-F-K` and unknown files are never
    moved;
  - settings come from S only when going to an older version;
  - re-update with progress on both timelines: Shano chooses keep, swap, or move the other tower
    to a free slot. The default overwrites nothing.

  Invalid choices are refused, including two choices that would fill one slot.
- **`SaveRestore`:**
  1. Recovers any interrupted journal first.
  2. Checks before anything changes: same filesystem, every file and source verified, and space.
  3. Takes a fresh pre-operation snapshot.
  4. Runs one journaled transaction:
     - `make-dir` creates `<UTC>-<seq>-from-<version>-<digest8>`;
     - `aside-file` moves each file by no-replace rename (bytes, mode and times kept; a file
       changed since checking is refused);
     - `restore-file` copies into a private staging file beside the destination, verifies it,
       applies the **recorded original mode and nanosecond time**, syncs, renames it no-replace
       into a free destination, and verifies it again.
  5. Commits, then verifies every restored file.
- **Undo** never removes anything it did not make:
  - an occupied destination is refused, never replaced;
  - if another writer creates a file where an original was set aside, both are kept: the new file
    in place, the original in the set-aside folder;
  - a set-aside folder is removed on undo only if it is empty.
- **Tests:**
  - a three-slot plan restored with exact metadata;
  - **a kill at every one of the transaction's 127 operations**, with recovery to exactly the old
    or the new state (both reached);
  - kills during recovery, recovered again;
  - **an injected failure at every operation**, reported honestly (nothing changed, or committed
    and completed);
  - low space refused up front;
  - a file appearing at a restore destination;
  - set-aside on another filesystem refused;
  - tampered restore journals refused;
  - **three successive upgrades and rollbacks**, with every tower ever written still present in
    the data, a snapshot or a set-aside folder;
  - a real ENOSPC during the restore copy on a tmpfs (`test_restore_low_space.sh`), rolled back to
    exactly the old state.

**Untested, and limits that still apply:**
- **Plans and restores are an engine, with no user interface yet.** The Versions & backups dialog,
  consent binding (§7.2) and the terminal commands are later stages.
- Injected faults and tmpfs ENOSPC are not real power loss or a real failing disk.
- The **SU3 session lock** (which keeps the game from writing during an operation), the health
  gate and pre-launch verification, and **SU4 owner key custody**, all remain mandatory before
  anything runs on Shano's machine.
- Frozen classifiers for b393040 and eaaffed are not built (D6 adds them only if Shano wants those
  builds as rollback targets).

### 14.8 SU2b hardening (revision 8; James 8080338494, Shano 8080466753)
Targeted fixes for James's three findings, each test written first and seen to fail.

**1. Reader verdicts follow the reader's protocol.** A verdict counts only when it is the single
well-formed verdict line and the exit status matches what that reader's protocol gives:

| Reader | Verdict lines | Openable | Damaged |
|---|---|---|---|
| `--check-save` (this build) | exactly one line starting `RBSB-CHECK-SAVE` | `ok …` with exit 0 | `refused …` with exit 1 |
| `--save-info` (6526a9b, frozen) | exactly one line starting `<file>:` | `OK - …` with exit 0 | `NOT READABLE - …` with exit 0 (that build always quits with 0) |

Anything else is `unreadable`: another status (42, 1 after ok, a crash), no verdict, two verdicts,
contradictory or duplicate verdicts, or a malformed one. A 19-case fake-reader table covers these
cases and the normal outcomes. The corpus agreement script now also requires every real refusal to
be a conforming `damaged`, never `unreadable`. Both real readers pass (17/17 each).

**2. A tower and its `.bak` never cross timelines.** Backups are paired after every slot is
decided, because a tower moved to a free slot fills another slot:
- a slot that receives a tower (restore, swap, bring back, `to_slot:M`) first sets aside whatever
  `.bak` it holds, then gets that tower's own `.bak` (same source, same source slot), or none;
- a slot whose tower is set aside sends its `.bak` with it;
- otherwise the `.bak` stays, and an orphan is reported as one.

Consent rows say which happens ("not paired, kept aside"). Tests cover this with and without an
incoming `.bak` and a destination orphan, including the alternate slot, and one executed restore
checks it end to end.

**3. Ownership is a recorded identity, never identical content.**
- `restore-file` records the staging file's identity (device, inode, birth time) in a
  journal-folder marker, synced before the no-replace rename. A rename keeps the inode.
- Replay treats the destination as done, and rollback removes it, only if it provably carries that
  identity and the restored bytes.
- Someone else's file, even with identical bytes, is refused, never adopted, never removed. Rollback
  keeps it, and the failure and recovery results list it under `preserved`.
- The inode alone is not enough: measured on ext4, a freed inode number is reused at once.
- On a filesystem without birth times an identity never proves ownership, so such files are kept
  and reported.

New tests:
- a same-bytes foreign writer before our rename (failed no-replace), before a crash (recovery) and
  after our rename (rollback); all three fail on the pre-fix code;
- an identity without a birth time never proves ownership.

**Also closed:** a fake `mv` first on `PATH` that really moves the file and exits 1. The move is
rejected, the restore is not reported as done, and recovery leaves a whole state. With the guard
temporarily removed, the test fails: the restore reported success with mixed data.

**Accepted (26 Dec 2026):** James recommended SU2b acceptance as a standalone engine milestone
(8084286428), and Shano approved it (8084387051). SU3 may proceed through its gates.

James's carry-forward for SU3 (8084286428):
- the session lock must be held throughout classify, consent, revalidate, apply and recovery;
- identity and hash checks alone cannot make an arbitrary external writer's check-and-unlink
  race atomic;
- keep conservative preservation and reporting;
- test contention with an active game.

**Still mandatory (SU3 gates):** consent binding, revalidation just before running, the session
lock, the pre-launch health gate. Shano's real saves stay untouched.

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

## 16. Revision 3 changes (James 8062585603, 8063651966; Shano 8063774538)

| Point | Where addressed |
|---|---|
| Active build is 6526a9b with a candidate-local test profile, desktop launcher, custom icon and NVIDIA offload; stale eaaffed references | §2, §3, §4.2, §5.5, §6.3, §10, T8, T13, T17 |
| Stable root under `~/Downloads/RBSB-Tower` as an option, with consent and nothing moved | §4.2 D1 options, §13 D1, T13 |
| Legacy import and migration for the actual active build | §5.5 (6526a9b hashes from CI 51762365751 / 51769022353), §6.3 (`--save-info` real reader, throwaway data root measured as required), §10 |
| Preserve the custom icon and offload configuration | §9.2, §13 D4, T15 |
| Launcher reporting must not trust an env `XDG_DATA_HOME` before `play-test-profile.sh`; explicit source and slot confirmation authoritative | §8.6, T18 |
| Stage and checksum the replacement before setting aside; interruption and recovery; unique set-aside names; no reliance on a last path check | §8.6, T18 |
| Concrete next gate and D1–D9 summary | §13, §14.1; scaling probes §14.2 |

## 17. Revision 4 changes (Shano's decisions; James 8074288188)
| Change | Where |
|---|---|
| D1–D9 recorded as decided, together with James's refinements; no action is authorised by the decisions alone | §13 |
| First trust without circularity; key custody and recovery | §14.3 (a) |
| Staged and active release records, with replay and retry rules | §14.3 (b) |
| `.`, `..` and empty path components refused; tar stream bytes and payload bytes kept separate | §14.3 (c) |
| Primitives demonstrated by `tools/su1/primitives_check.sh`, run in CI. Two findings: Godot never calls fsync, and `DirAccess.rename` replaces existing files | §14.3 (d) |
| Request versus verify; legacy health check; ready versus accepted | §14.4 |

## 18. Revision 5 changes (SU1 implementation)
| Change | Where |
|---|---|
| `unpacked_bytes` split into `tar_bytes` (exact stream) and `payload_bytes` | §5.2 |
| ASCII-only canonical JSON in place of NFC | §5.2 |
| `.`/`..`, sorted files, ustar name length, `.sh` 0755 rule | §5.2 |
| Streaming decompression; `decompress_dynamic` hangs (measured) | §7.3 |
| SU1 as implemented, with tests and limits | §14.5 |

## 19. Revision 6 changes (SU2a, James's SU1 review 8076232906)
| Change | Where |
|---|---|
| Journal moved forward: SU2a (journal, staging transaction, replace step); SU2b (snapshots and saves) | §14.6 |
| Retry and resume rule; rotation applied once; when a fresh signature is needed | §14.6 |
| In-band rotation may only retire its signer (`revoked` refused) | §14.6, §5.6 |
| Private staging folder proven before writing; mode durability; 0500 moves; 0500 is not immutability | §14.6 |
| Hardening: commit carries clean-up; modes kept through moves; sealed vs transitional checks; journal read and sequence validation; recovery-pending reports; same-filesystem renames | §14.6.1 |

## 20. Revision 7 changes (SU2b, James 8077934920, Shano 8077958126)
| Change | Where |
|---|---|
| Carry-forward journal rules (done/no-open, exact reverse undo, owned clean-up, symlinked ancestors, re-sync); `mv --no-copy` against bind mounts; locale-independent `stat %f` | §14.7 |
| Protected set and verified snapshots with original modes and nanosecond times | §14.7, §6.2 |
| `--check-save` in the game; `SaveClassifier` with the real readers (6526a9b `--save-info`); corpus agreement in CI | §14.7, §6.3 |
| Save plans for every §6.5 row, including both timelines; journaled restores with set-aside, pre-operation snapshot, kill/failure matrices and real low space | §14.7, §6.5 |

## 21. Revision 8 changes (SU2b hardening, James 8080338494, Shano 8080466753)
| Change | Where |
|---|---|
| Reader verdicts need the protocol's exit status and exactly one well-formed verdict | §14.8, §6.3 |
| Explicit tower/`.bak` pairing; orphan `.bak` set aside, never paired; `to_slot` brings the tower's own `.bak` | §14.8, §6.5 |
| Restore ownership by recorded device/inode/birth-time identity; same-bytes foreign files preserved and reported | §14.8 |
| Fake non-zero `mv` exit tested | §14.8 |

## 22. Revision 9: built-in upgrades and the `.deb` package (Shano's requirement 8085327396; design for review)

**Status:** recorded and reconciled with SU3/SU4. Nothing is implemented, and nothing changes
SU3's agreed gates.

**The requirement.** At every approved playable beta or stable milestone, Shano wants:
1. an in-game upgrade path, so the installed game updates without unpacking a build or
   repointing the launcher;
2. an installable amd64 `.deb` for Linux Mint and Ubuntu.

### 22.1 Two install modes, always explicit
| | Portable (user-owned) | Debian package (dpkg-managed) |
|---|---|---|
| Game files | in the user's home (§4, D1) | `/opt/rbsb-tower/`, owned by root and dpkg (proposed) |
| Who replaces them | the SU updater (§7–§9), no root | only the system package manager |
| Saves and settings | `~/.local/share/RBSB-Tower/` | the same folder; dpkg never touches it |
| Rollback | §6.5 compatible pair, by the updater | reinstall the previous verified `.deb`, then the §6.5 save plan |

- The game reports its mode in Help → About and in the Updates dialog. The mode is decided by the
  install location (a dpkg-owned path), never guessed from files that could be copied.
- **No two updaters on one install.** In package mode, the in-game flow never writes
  package-owned files and never runs as root. It hands a verified `.deb` to the system package
  manager, and the user authorises the install as usual (for example the desktop's package
  installer, or `pkexec`). The exact handoff is decision D10.
- In portable mode, only the SU updater path is used, once it has passed its gates. Moving from
  portable to package mode is a one-time, consented migration (§22.3).

### 22.2 What carries over unchanged from the SU design
- **Trust (§5).** The same signed manifest lists every artefact with its digest, the `.deb`
  included. A `.deb` that does not match a signed manifest is never offered or handed over.
  Signed metadata and verified payloads stay mandatory for production updates.
- **Channels.** The manifest's channel field is `beta` or `stable`. Betas are opt-in. Only
  explicitly approved milestones are advertised, never CI builds.
- **Saves first (§6).**
  - Before an upgrade in either mode: a verified snapshot (SU2b), then the save plan.
  - The new version's own reader classifies the saves (`--check-save`). In package mode the
    candidate `.deb` is unpacked as the user into a throwaway folder (`dpkg-deb -x`, no root),
    and its binary runs only as a sandboxed reader, before anything is installed.
  - No save is overwritten without consent. Shano's real saves remain out of scope for
    development (§6.6).
- **Consent (§7.2).** Bound to the exact digest, version and channel shown: installed and
  proposed version, the changelog, the save plan and the rollback route.
  - No forced or silent updates.
  - Progress, errors and cancellation are shown.
- **Offline first.** "Install from file" (SU4) works with no network. "Check for updates" is SU5
  and still needs separate network approval (D3).

### 22.3 New work, as stages
| Stage | Content | Depends on |
|---|---|---|
| SU4 (extended) | The Updates dialog shows installed vs proposed version, channel, changelog and save plan; "Install from file" for both modes (the package mode hands off to the system); the mode shown. | SU1–SU3 |
| SU7 | The `.deb` package: versioned metadata, dependencies, a desktop/menu entry, the approved icon, licence notices, and a launcher that keeps working across versions. Tested on clean Mint and Ubuntu systems (VM or container): install, upgrade, downgrade/rollback, uninstall, purge and reinstall; saves and settings survive all of them. Also: migration from existing portable betas (explicit source selection, backups first) and the handoff tests (offline, failure, cancellation, wrong channel, wrong package, recovery). | SU4, SU6 |
| SU5 | The online check, both modes; separate approval. | SU4 |

The first packaged milestone needs SU7 and James's QA. Until then, any test beta is labelled
manual/test-only and comes with the verified manual migration procedure.

### 22.4 Decisions for Shano (proposed; not decided)
| # | Decision | Options | Recommendation |
|---|---|---|---|
| D10 | How the game hands a `.deb` to the system | Open it in the desktop's package installer; or run `pkexec apt install ./file.deb` after showing the exact command | The desktop installer (the familiar Mint prompt). `pkexec` as a fallback, with the exact command shown first. |
| D11 | Where packages come from | Files attached to approved releases (install from file / SU5 check), or a signed apt repository | Files from approved releases; an apt repository adds hosting, a second key and its own signing process. |
| D12 | Install location and package name | `/opt/rbsb-tower` with package `rbsb-tower`, or `/usr/games` | `/opt/rbsb-tower`, package `rbsb-tower`: the game ships as one self-contained bundle. |
| D13 | Portable mode after packaging | Keep it for test builds, or retire it | Keep it for test builds and for Shano's current setup until he chooses to migrate. |

## 23. Revision 10: the next private beta as a `.deb` with in-game updates (owner request via James 8162086351; proposal)

**Status:** proposal for review. Nothing in this section is implemented. It does not accept B3.3,
start other gated work, create hosting, generate or use keys, or publish anything.

**The requirement.** The next private beta must:
- ship as an installable `.deb` for Linux Mint and Ubuntu amd64;
- update from inside the game: no new archive to extract, no shortcut to change.

James's QA points in 8162086351 are the acceptance criteria (§23.6). This section turns §22 into a
delivery plan for that beta.

### 23.1 What already exists and is reused
- **Trust (SU1).** Strict signed-manifest verifier with RSA keys and anti-replay sequence; the
  manifest has `channel`, `sequence`, `version`, `build_commit`, `notes` and per-file digests.
  `tools/su1/rbsb_sign.gd` signs offline. Tests use test keys only.
- **Saves (SU2a/SU2b).** Crash-durable journal, verified snapshots of the protected set, the
  new build's own reader (`--check-save`), save plans and restore transactions, low-space and
  interruption handling.
- **Visibility.** The loaded slot and the build commit are already on screen (`1b858a5`).
- **Packaging.** `tools/build.sh` (reproducible export) and `tools/package.sh` (reproducible archive,
  checksums), with CI checks for both.

Not built yet: the Updates dialog (SU4), the package (SU7), the online check (SU5) and import.

### 23.2 The package (SU7)
- **Identity, distinct from a future stable channel** (D12):
  - package `rbsb-tower-beta`, installed under `/opt/rbsb-tower-beta/`, owned by dpkg;
  - launch command `/usr/bin/rbsb-tower-beta`, a small script that runs the bundled binary and
    never needs root;
  - menu entry `rbsb-tower-beta.desktop` ("RBSB-Tower (Beta)") in `/usr/share/applications/`;
  - the approved icon in `/usr/share/icons/hicolor/<size>/apps/rbsb-tower-beta.png`.

  A later stable package would be `rbsb-tower`, with its own names. The two can be installed side
  by side.
- **Versions** sort upgrades correctly: `0.2.0~beta<N>`, where N is the beta number, which never
  decreases and also serves as the manifest `sequence`. The commit goes in the build stamp (About)
  and the package description, not in the version.
- **Dependencies:** only libraries the Godot binary actually loads (C library, X11/Wayland
  client, OpenGL/Vulkan loader, fontconfig, sound). The list is checked by installing the package
  on clean containers, not guessed.
- **GPU** (D15): the menu entry asks for the discrete GPU (`PrefersNonDefaultGPU=true`). An
  explicit "Play on NVIDIA GPU" action uses the PRIME offload variables Shano's own launcher uses
  today. Whether Cinnamon honours each of these is checked on his machine.
- **Building and checking:**
  - `dpkg-deb --root-owner-group` with fixed timestamps (`SOURCE_DATE_EPOCH`), so rebuilding a
    commit gives the same bytes;
  - `lintian` and `desktop-file-validate` in CI;
  - maintainer scripts limited to refreshing the icon and menu caches. **They never touch anyone's
    home folder**, so install, upgrade, remove and purge can't change saves.
- **Private assets.** The private beta `.deb` contains the git-ignored MakeHuman people and the
  founder set (8131443412, 8135797501). Like today's private archives, it is never attached to
  public GitHub, evidence branches or CI artefacts. CI builds and tests a Classic-only package
  instead.

### 23.3 Player data: per user, outside the install, survives everything
- **Location** (D14): `~/.local/share/RBSB-Tower-Beta/`, the beta channel's own folder. It holds
  saves (names included), settings and preferences. Nothing in dpkg's file list points inside it, so upgrade,
  reinstall, `apt remove` and even `apt purge` leave it alone. The normal `~/.local/share/RBSB-Tower/`
  folder, which holds older towers, is never written by the beta.
- **One-time import** from existing standalone betas, offered in the game and never automatic:
  1. The game finds candidate folders and lists each slot with its day and time, people, named
     count, format and save date; the player can also choose a folder.
  2. Anything this build can't read is shown and skipped.
  3. The player ticks what to import. Before anything is copied, a verified snapshot (SU2b) is
     taken of the beta folder.
  4. **Collisions** never overwrite: the player picks a free slot or skips. Sources are only read,
     never changed or deleted.
  5. Each imported file is then read back with the game's own loader.
- **Format safety stays as it is:**
  - older formats are upgraded only when the player saves, with the verified `pre-N` copy (the
    format 12 copy included);
  - a save from a newer version is refused, never altered.
- **Rollback.** Installing an older beta (`apt install ./older.deb`) runs the §6.5 compatible-pair
  check first. If saves are newer than the older build can read, the Updates dialog says which
  slots are affected and uses the snapshot taken before the upgrade.
- **On screen:** the top bar already names the slot. About and the Updates dialog also show
  "Beta channel · package install · build <commit>" and the data folder.

### 23.4 In-game updates (SU4 + SU5)
**Menu → Updates…** (the same dialog in both modes) shows:
- the installed version and build;
- the available version and build, with its release notes;
- the save plan;
- **Check for updates** and **Install from file…**.

**The flow:**
1. **Check** (network; only with D3): fetch the signed manifest for channel `beta`. The optional
   check at start is off by default. When it's on, it never blocks play and never shows an error
   just for being offline.
2. **Download** (only after the player chooses to): shows progress and can be cancelled.
   - Free space is checked first, and an interrupted download resumes or starts again.
   - The file goes to a user-owned staging folder.
   - Its size and SHA-256 must match the signed manifest.
   - A damaged, oversized, wrong-channel, wrong-package or older-sequence file is rejected and
     deleted, with a plain message.
3. **Install gate:** refused while the open tower has unsaved changes ("Save first"). Then a
   verified snapshot is taken, and the new build's reader (unpacked as the user with
   `dpkg-deb -x`, never installed) checks every slot. The plan and notes are shown for confirmation.
4. **Hand-off** (D10): the game never runs as root and never writes package files. The system's
   own privilege prompt does the install (polkit). The game waits for the package system's
   answer, then confirms the installed version with `dpkg-query`.
5. **Restart:** "Restart now" relaunches through the stable launch command. A failed, cancelled or
   refused install leaves the current version and its saves exactly as they were.

**Install from file…** runs the same flow from step 2's checks with no network. It is the
fallback for offline use, and for the first install, which is a normal double-click on the `.deb`.

### 23.5 Private delivery and signing (D11, D2)
The beta contains private assets, and the RBSB-Tower repository is public. So the update channel
must be private and authenticated. Options:

| | A: private GitHub repository for beta releases (recommended) | B: private signed apt repository | C: files only, no network |
|---|---|---|---|
| How Shano gets updates | in game: Check → Download → Install | Mint's Update Manager (and in game) | Claude sends the `.deb` in conversation; in game: Install from file |
| Hosting and cost | none: a private repository on the account Shano already uses | paid storage plus an authenticated web front, set up and kept running | none |
| Authentication | a **read-only fine-grained token for that one repository**, entered once in the game and stored only in `~/.config/rbsb-tower-beta/` (owner-only permissions); never in the package, logs, reports or this repository; can be revoked at any time | HTTP authentication in apt's `auth.conf` | none needed |
| Signing | Shano signs each release manifest offline with `rbsb_sign` (D2; Claude and CI never sign) | the same, plus a second (GPG) key for the apt repository | the same manifest signature |
| Meets "update in game" | yes | yes (and native Mint updates) | partly: no download, but no archive or shortcut changes |

- Hosts the game would contact under A: `api.github.com` and GitHub's release-download host,
  only when Shano presses Check or turns on the start-up check.
- The repository would be created by Shano. I can offer the creation form, but only he can
  create it.
- Publishing a beta to it still needs his approval each time.

### 23.6 Acceptance and QA evidence
- **CI (Classic-only package, synthetic saves, test keys only),** on clean Ubuntu 22.04 and 24.04
  and Linux Mint 21 and 22 containers:
  - install, launch-command and menu-entry checks, icon in place;
  - upgrade beta N → N+1 with saves, names and settings intact; a real save → upgrade → reload →
    Find of named people;
  - remove, purge and reinstall with data intact;
  - downgrade with the newer-save check;
  - tampered, truncated, wrong-signature, wrong-channel and replayed packages rejected;
  - interrupted download recovery; low disk; failed or cancelled hand-off.
- **Import tests:** format 9–12 standalone profiles, collisions, unreadable files, read-only
  sources.
- **Existing suite and CI kept green.**
- **On Shano's machine (only he can show these):** the menu entry and icon before and after an
  update; the polkit prompt; the GPU choice; the update from one private beta to the next.
- **Delivery:** the private `.deb` and its SHA-256 come in conversation, only after the review
  gates and validation.

### 23.7 Stages, each reviewed
| Stage | Content | Needs |
|---|---|---|
| PKG1 | The package: identity, launcher, icon, beta data folder, About shows mode, channel and data folder; reproducible build; CI install, upgrade, remove, purge and reinstall | D12, D14, D15 |
| PKG2 | Import from standalone betas (reusing SU2b snapshots and plans) | PKG1 |
| PKG3 | Updates dialog, Install from file, save gate, hand-off, restart; tamper and failure tests | PKG1, D10 |
| PKG4 | Check for updates and download over the private channel | PKG3, D3, D11 |

Then the private beta `.deb`, sent in conversation. With option C instead of A, PKG4 is dropped
and the beta still installs and updates from file.

### 23.7a Decisions taken (Shano "Approved.", recorded by James 8162255336)
- **D3:** an optional update check for the private beta; start-up check off by default.
- **D11:** option A in principle. Prefer the OS keyring; agree a secure alternative before storing
  any credential. Nothing is created yet.
- **D10:** polkit through the package system, validated on stock Mint.
- **D12, D14, D15:** as proposed. Both Intel Arc and the RTX 4060 must work, with a working
  default-GPU path.
- **D2:** Shano signs offline.
- PKG1 may start; each later stage has its own review gate.

### 23.7b PKG1 as delivered (for review)
- **Package** (`tools/deb.sh`):
  - `rbsb-tower-beta`, version `<game>~beta<N>`;
  - installs `/opt/rbsb-tower-beta/` (binary, pack, `override.cfg`), `/usr/games/rbsb-tower-beta`,
    the menu entry, the hicolor SVG icon, a manual page, and docs with the notices and the pack
    listing;
  - the menu entry sets `PrefersNonDefaultGPU=true` and has the actions `--nvidia` (PRIME offload
    variables) and `--default-gpu` (clears them; the working default path).
- **Deviation from 23.2:**
  - the launch command is `/usr/games/rbsb-tower-beta` rather than `/usr/bin` (the Debian place
    for games, which lintian requires for section `games`);
  - there are no maintainer scripts at all, because dpkg's triggers refresh the menu and icon caches.
- **lintian** is clean. Three overrides, each with its reason:
  - files under `/opt` (a third-party add-on);
  - libraries the official Godot build embeds;
  - the official template is not built as PIE.
- **Data folder:** `override.cfg` sets `custom_user_dir_name="RBSB-Tower-Beta"`. Checked on the real
  export: one beside the binary takes effect, one in the working folder does not.
- **Install mode:** `InstallInfo` decides it from the executable's exact folder
  (`/opt/rbsb-tower-beta`). It is shown on the main menu, in About and in the system report.
- **Lifecycle test** (`tools/tests/test_deb_lifecycle.sh`, 42 checks):
  - install;
  - upgrade N→N+1;
  - downgrade (refused without `--allow-downgrades`, then allowed);
  - truncated package (refused, nothing changed);
  - interrupted run (`dpkg --unpack` → `iU`, recovered with `dpkg --configure -a`);
  - remove, reinstall, purge and reinstall.

  After each step, a test user's saves and settings must be byte-identical, and the installed
  game must load the tower and find Ross, Sam and Michele exactly once (QA scenario `pkg-find`).
- **Not covered by PKG1:** kill-at-random-point dpkg interruption (only the unpacked-not-configured
  state is tested); the polkit hand-off (PKG3); real desktop menus, icons and GPU behaviour, which
  need Shano's machine.

### 23.7c PKG2 as delivered (for review)
PKG1 accepted by Shano (James 8164558269): `/usr/games`, no maintainer scripts, the no-reply
maintainer address, and packaged releases starting at `0.2.0~beta1`.

**Import from an earlier standalone beta** (`src/persistence/profile_import.gd`, the main menu's
"Import from an Earlier Beta", `Dialogs.ImportDialog`):
- Offered only when the game's data folder is the beta channel's own (`RBSB-Tower-Beta`). The
  source is the standalone betas' folder beside it (`~/.local/share/RBSB-Tower`), or any folder the
  player chooses ("Choose Folder…").
- The dialog lists slots 1–3 of the source, read with the game's own loader:
  - each shows its day and time, balance, people, named count, format and save date;
  - a damaged save is offered from its backup when that one loads, and says so;
  - a save from a newer version, or one that can't be read, is shown with the reason and can't be
    chosen.
- **Nothing is chosen until the player chooses:** each slot starts at "Skip", and only free slots of
  this game are offered. A slot is free only with no save, no backup and no temp file. Two towers
  into one slot disables Import and says why.
- Settings are offered only when this game has none.
- On Import:
  1. every choice is checked again;
  2. the source files are read;
  3. a **verified SU2b snapshot** of this game's data is taken into `<data>/backups/` (a failure
     here copies nothing);
  4. each save is written to `slot_N.rbsbsave.tmp`, synced, renamed into place and synced;
  5. each is read back with the game's loader: identical bytes, same people, same named count.
- A failure removes only the file this import placed for that slot, stops, and reports exactly
  which slots were imported before it and where the backup is.
- **The source is only ever read.** The tests compare its contents, modes and times before and
  after.

**Deviation: shared updater core.** §20 kept all of `updater/` out of the game's export, and it
still is. The import reuses the verified snapshot, so the four scripts both the game and the
updater need now live in **`src/updater_core/`**: `save_snapshot.gd`, `updater_io.gd`,
`updater_result.gd` and `canonical_json.gd`. None of them holds signature, manifest, journal, trust
or install code. The updater's own export must include `src/updater_core/` (SU4).

A unit test fails if:
- `updater/*` is not excluded;
- or anything the game carries uses a class defined in `updater/`.

The package test found the second case: `SaveSnapshot` used `RsaKey` for its digests, and the
installed game didn't compile. The digest moved to `UpdaterIO.sha256_bytes`.

A first attempt exported the four from a partly excluded `updater/`. That made CI's two exports
differ (CI run 52404982289, found with `tools/pck_diff.py`): Godot lists exported classes folder by
folder, and in the partly excluded folder the order varied. In a folder exported whole they come
out sorted, like every other folder.

**Former limitation: coreutils ≥ 9.4 (lifted by PKG2.2, §23.7e).** The snapshot's no-replace rename
used to need `mv --no-copy` (coreutils 9.4: Mint 22, Ubuntu 24.04); on Mint 21 / Ubuntu 22.04
(8.32) the import refused before copying anything. PKG2.2 makes it work there with the same
guarantees; the lifecycle test now expects the import to succeed on all four systems.

**Tests:**
- `test_profile_import` (11 tests): scan, unreadable or newer saves, backup fallback, an exact copy
  with names, occupied slots, bad choices, settings, a failed snapshot, every copy step failed in
  turn, and the export guard.
- `test_pkg2_import_flow` (4 tests): the real menu and dialog.
- The lifecycle test's import step on the installed package (46 checks in total).

### 23.7d PKG2.1: a slot's separate backup (for review)
Approved in 8169883813: "For healthy primary plus `.bak`, permit explicit optional backup import
into a different free slot (label its timestamp/format, never overwrite, no automatic duplicate
import)."

**Behaviour:**
- `ProfileImport.scan` sets `Candidate.previous` only when the save loads, the `.bak` loads, and
  the two differ by SHA-256.
- When only the `.bak` loads, PKG2's existing rule applies: the backup is offered *instead of* the
  save.
- `run(..., backups = {from: to})` treats each chosen backup as a job after the saves:
  - the same checks (a known slot, an importable candidate, a free destination, and no destination
    shared with any other choice);
  - the same single snapshot first;
  - the same `.tmp` → sync → rename → directory-sync placement;
  - the same read-back verification (SHA, loader, people and named counts).
- The backup becomes an ordinary `slot_M.rbsbsave` and is never written as a `.bak`.
- `Outcome.imported_backups` lists them separately. The completion message says "The backup of
  slot N of the earlier beta (the save before its last) is now slot M."

**Tests:**
- unit: the offer rules; a save and its backup into two slots; the backup alone; every refused
  combination with nothing written; each post-snapshot I/O step failed in turn;
- integration: the dialog row, Skip by default, the clash disabling Import, the result message,
  and both towers loading with their names.

### 23.7e PKG2.2: the import on Mint 21 / Ubuntu 22.04 (coreutils 8.32)
Required by 8169883813: "the safe refusal stays until a no-replace rename that works on Mint 21
and Ubuntu 22.04 is built and verified; backup durability and overwrite safeguards must not be
weakened."

**Measured with Ubuntu 22.04's own binaries** (coreutils 8.32-4.1ubuntu1.4, util-linux
2.37.2-4ubuntu3.6, SHA-256 checked against the jammy-updates index), with strace:
- `mv -n -T` already renames with `renameat2(RENAME_NOREPLACE)`, files and folders, and refuses an
  existing name, an empty folder included (EEXIST). But it **exits 0** on that refusal.
- It has no `--no-copy`. Across two bind mounts of one filesystem (same device number) renameat2
  fails with EXDEV and mv **copies, then deletes the source** (exit 0).
- `findmnt -n -o ID -T` reports different mount IDs for the two bind mounts.
- `cp --update=none` does not exist; `cp -n` creates with `O_CREAT|O_EXCL`, never replaces, exits 0.
- Every other tool the layer calls (`stat` formats, `df --output`, `sync FILE DIR`, `touch -h -d`,
  `rmdir`, `realpath -m`, `id -u`) behaves the same on 8.32.

**What changed** (`src/updater_core/updater_io.gd` only):
- The layer asks once per instance whether `mv --no-copy` and `cp --update=none` exist (an
  unknown option fails before `--version` is read).
- With both (≥ 9.4): unchanged.
- Without `--no-copy`: before the rename, the source and the destination's folder must report the
  **same findmnt mount ID**; otherwise, or if the ID can't be read, `ERR_UNAVAILABLE` before any
  change. Within one mount rename(2) cannot return EXDEV, so mv never reaches its copy fallback.
  The inode post-check stays: a moved name with a different inode is never accepted.
- The result is read with "source still there" first, so an exit-0 refusal is "already exists",
  never OK (it was already handled; now in one place, `_noreplace_result`, unit tested).
- Without `--update=none`: `cp -n` (same O_EXCL creation); the existing pre-check and the caller's
  digest check are unchanged.
- No sync, durability or overwrite check was removed or relaxed.

**Residual (inferred, not tested):** a mount appearing at the destination between the mount-ID
check and the rename would need another program acting as the same user mid-import, which §3 puts
out of scope; even then the inode post-check refuses a copied result, though the source would
already be deleted by mv (the snapshot source is the game's own temporary folder, not a save).

**Tests:**
- `test_pkg22_old_coreutils` (9 tests): 8.32-like stand-ins (no `--no-copy`, exit 0 on refusal,
  no `--update=`): capability probes; file and folder renames keep the inode; no replace or nest;
  an exit-0 refusal is a refusal; two mount IDs and an unreadable mount are refused before mv
  runs; ≥ 9.4 still uses `--no-copy` without findmnt; exclusive copy keeps mode and ns time; the
  whole import with its snapshot.
- The real 8.32 binaries first in PATH: `test_su2*` (87), `test_profile_import` (15),
  `test_pkg2*` (14) all pass.
- `test_rename_bind_mount.sh` repeats its real bind-mount checks with 8.32
  (`tools/tests/old_coreutils.sh` fetches the pinned packages): the 8.32 control copies; the game
  refuses across the bind mount with nothing copied; renames within one mount keep the inode; an
  existing name is never replaced.
- `test_deb_lifecycle.sh` now expects the import to pass on Ubuntu 22.04, Mint 21, Ubuntu 24.04
  and Mint 22 containers.

### 23.7f PKG3 plan: Install from file, save gate, polkit hand-off (for review)
Approved to start (8181541594). Built and tested with **test keys only**; nothing is signed with a
real key, and no key, repository or credential is created.

**What the player sees.** Main menu (and pause menu) → **Updates…**: installed version, build and
mode; **Install from file…**. A file picker takes the `.deb` and its signed description
(`<deb>.manifest.json` + `.sig`, delivered with it). The dialog then shows the new version, its
notes, what happens to each save, and **Install**. "Check for updates" appears only with PKG4.

**Steps, each refusing with a plain reason and changing nothing:**
1. **Verify the description** with the existing `ManifestVerifier` and `TrustState` (RSA-3072,
   canonical JSON, key validity, anti-replay by sequence). A new manifest **kind `deb`** (schema
   version 2) names the package, version, architecture, channel `beta`, build commit, size and
   SHA-256 of the `.deb`, notes, and sequence. Version 1 (archives) is unchanged.
2. **Verify the file** as the user: regular file, not a link, size and SHA-256 as signed; then
   `dpkg-deb -f` must report `Package: rbsb-tower-beta`, `Architecture: amd64` and the signed
   version, and that version must be newer than the installed one (`dpkg --compare-versions`).
   Downgrades are refused here (manual route only).
3. **Save gate:** refused while the open tower has unsaved changes ("Save first"). A verified
   snapshot of the beta data folder is taken (SU2b), then the new build's own reader, unpacked as
   the user with `dpkg-deb -x` into a private temporary folder and never installed, classifies
   every slot (`--check-save`). Any slot the new build can't read stops the install.
4. **Hand-off (D10):** the game never runs as root. The package installs a small reviewed helper,
   `/usr/libexec/rbsb-tower-beta/install-update`, with its own polkit action
   (`org.rbsb.tower-beta.install-update`, admin password every time). The game runs
   `pkexec <helper> <deb> <manifest> <sig>`. The helper, as root:
   - copies the three files into a fresh root-owned folder (no time-of-check gap);
   - **checks the signature itself** with `openssl` against the trusted public keys installed
     root-owned in `/opt/rbsb-tower-beta/trust/`, and the copy's size and SHA-256 against the
     signed manifest (parsed with `python3 -I`; both are part of stock Mint);
   - accepts only package `rbsb-tower-beta`, architecture amd64, a newer version;
   - runs exactly `apt-get install --no-install-recommends -y <copy>` and nothing else.
   The package gains `Depends: pkexec | policykit-1, openssl, python3` (all on stock Mint 21/22),
   so the hand-off never relies on PackageKit.
5. **Confirm and restart:** `dpkg-query` must show the new version; then "Restart now" relaunches
   `/usr/games/rbsb-tower-beta`. Cancelled, refused or failed: the installed version and saves are
   untouched, and the dialog says which step stopped.

**Tests (written first):** manifest v2 schema and tamper refusals (wrong key, signature, channel,
package, architecture, older or replayed sequence, size, hash, truncated, link); the save gate;
the new build's reader check with an unreadable slot; the helper on its own as root in CI (good,
tampered, wrong package, downgrade, symlink, swapped file after signing), plus a real beta N → N+1
upgrade through it on Mint 21, 22 and Ubuntu 22.04, 24.04, with saves, names and settings intact.
CI cannot show the polkit password prompt: that and the restart are checked on Shano's machine.

**Decided: Option A (Shano, via James 8196930430).** The tool is `tools/release/rbsb-release`
(owner guide and review notes: `docs/RELEASE-SIGNING.md`). It waits for James's independent review
and rebuild before Shano makes the production key. The original options are kept below for the
record.

**Was open for Shano and James: a real signing key before beta2.** `rbsb_sign` is still test-keys-only
(§14.3 (a): the private key file is not passphrase-encrypted, and the owner bootstrap waits for
James's independent rebuild). Without Shano's public key inside beta2, beta2 can't verify a real
beta3. Options:
- **A (recommended):** close §14.3 (a) by having `rbsb_sign` generate and use a
  passphrase-encrypted key through the system `openssl` on Shano's machine (the private key never
  leaves it). James rebuilds and reviews the tool, then Shano runs one command to make his key, and
  its public half goes into beta2.
- **B:** beta2 ships PKG3 with no real key. Install from file then stays visibly disabled
  ("Not set up yet: this build has no release key"), and beta3 is installed with `apt` as now.

#### 23.7f.1 Status (PKG3a, PKG3b and PKG3c built; owner-machine checks outstanding)

- **PKG3a** (`eed33b7`): `DebManifest` (version 2, kind `deb`), `ManifestVerifier.verify_deb`,
  `DebFileCheck` (newer by dpkg order, regular file, signed name/size/SHA-256, `dpkg-deb -f`
  identity). 9 tests, 122 checks; six mutations each caught.
- **PKG3b**: `/usr/libexec/rbsb-tower-beta/install-update` (Python standard library, `-I`),
  polkit action `org.rbsb.tower-beta.install-update` (`auth_admin` for any, inactive and active
  sessions; nothing remembered), `Depends: pkexec | policykit-1, openssl, python3`.
  `tools/deb.sh --trust-key PUBLIC.pem` writes `/opt/rbsb-tower-beta/trust/trust.json` (public
  keys only; private keys refused). Without it the package carries no key and the game will say
  Install from file is not set up. `tools/package/deb_manifest.gd` writes the description;
  `rbsb_sign --sign` now signs `deb` descriptions as well as archives.
- **Helper test** (`tools/tests/test_pkg3_helper.sh`, CI job `pkg3-helper` on Ubuntu 22.04/24.04
  and Mint 21/22, TEST keys made per run): 26 checks: dependencies and ownership; refuses the
  installed version again, a changed byte, a truncated file, an edited description, an untrusted
  signature, a link, a file owned by someone else, a renamed file, the older package under the
  newer description, no arguments, and running without root; saves unchanged and no work folder
  left after each; the signed update installs; replay and downgrade are then refused; purge
  keeps saves. Local run (Ubuntu 24.04 container): all 26 passed; four helper mutations (hash,
  owner, newer, signature) each caught.
- **PKG3c**: `DebUpdate` (load_trust, check, install: save gate, re-check, verified snapshot,
  the new build's reader on every slot from a private `dpkg-deb -x` copy that is removed
  afterwards, `pkexec` hand-off, `dpkg-query` confirmation) and the Updates, confirm, progress
  and installed dialogs (main and pause menus; Restart Now or Quit only). External commands go
  through an injected runner in tests. 15 core tests and 6 game-scene tests; six ordering
  mutations each caught.
- **Shared core boundary:** because the game itself verifies the file (this design), the
  verification closure moved from `updater/` (not exported) to `src/updater_core/` (exported):
  `ManifestVerifier`, `UpdateManifest`, `TrustState`, `RsaKey`, `SaveClassifier`, `DebManifest`,
  `DebFileCheck`, `DebUpdate`. The archive updater (`Journal`, `JournalSteps`, `SavePlan`,
  `SaveRestore`, `UpdateTransactions`, `UstarReader`) stays out of the game; the guard test now
  names both sides explicitly.
- **Commands without a shell (`SafeExec`):** the installed-build check found that Godot 4.7.2's
  `OS.execute` passes arguments through `/bin/sh` inside double quotes (`$`, `$(…)` and backquotes
  are interpreted). All runtime commands (snapshot, restore, classifier, import, PKG3) now go
  through `SafeExec` (`OS.execute_with_pipe`, execvp, arguments literal); a guard test forbids
  direct calls in `src/`, `updater/` and `tools/`.
- **Not testable in CI:** the polkit password dialog itself (no desktop session) and the restart.
  They are checked on Shano's Mint machine with beta2.

### 23.8 Decisions for Shano
| # | Decision | Recommendation |
|---|---|---|
| D3 (revisited) | Allow an optional, player-started network check for updates. The game stays fully playable offline; nothing is sent except the request for the manifest and the package. | Allow, for the beta channel only; start-up check off by default. |
| D10 | How the install is authorised | The system's polkit prompt via the package system (PackageKit if stock Mint provides it, otherwise `pkexec apt-get install` with the exact command shown first). Opening Mint's package installer remains the manual route. Checked on a Mint container before it is built. |
| D11 | Private delivery channel | A: a private GitHub repository plus a read-only token (§23.5). |
| D12 | Package identity | `rbsb-tower-beta` in `/opt/rbsb-tower-beta`, versions `0.2.0~beta<N>`. |
| D14 | Beta data folder | Its own `~/.local/share/RBSB-Tower-Beta/`, with an explicit import. |
| D15 | GPU | Discrete-GPU preference on the menu entry plus an explicit NVIDIA action; confirmed on his machine. |
| D2 (confirm) | Who signs | Shano, offline, one command per beta; Claude and CI never sign. |

Created By Shane BlackbuRn

