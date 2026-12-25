# Safe beta updates: design proposal (Beta 2 roadmap stage 6)

Created By Shane BlackbuRn

**Status:** design only, for Shano's review and explicit approval before any implementation.
Nothing here has been built, published, installed or run as an update. Sources: owner requirement
8027620091; James's P3.2 sign-off 8052315933 and review 8051410943; BETA2-ROADMAP.md stage 6.
Decisions that need Shano are marked **[D1]**–**[D8]** and collected in §12. Each has a
recommendation.

## 1. Goals and non-goals

**Goals**
- Shano updates the game he is already playing to a newer **approved** beta without starting his
  tower again, without moving folders, and without recreating his desktop shortcut or icon.
- His saves and settings are **always** backed up, and the backup is verified, before a new version
  can open them. No original is ever deleted, and the game never silently resets anything.
- An update is verified (integrity and authenticity) before anything from it is executed.
- The update activates in a single atomic step, and only after the game has exited. Any failure
  leaves the installed version working.
- Rollback goes to a **compatible pair**: an older binary together with saves it can open. That
  holds even after a newer version has migrated and saved them.
- No root, no system-wide install, nothing outside Shano's home folder.
- Offline play is never affected. An **offline route** (install from a local file) works with no
  network at all.
- Nothing is applied without Shano's explicit approval in that session.

**Non-goals (not in this stage)**
- Automatic or silent updates; background services; scheduled checks outside the game.
- Delta or partial patches: every update is a whole, verified build.
- Converting a newer save down to an older format (no lossy down-conversion; see §6.4).
- Windows/macOS, Flatpak/Snap/AppImage packaging, system package managers.
- Publishing a release. Each published beta still needs Shano's approval under CLAUDE.md, and this
  design changes nothing about that.

## 2. What exists today (facts this design builds on)

| Area | Today |
|---|---|
| Distribution | `tools/package.sh` makes a reproducible `RBSB-Tower-<ver>-<candidate>-<commit>-linux-x86_64.tar.gz` and `SHA256SUMS.txt`. Every file inside also has a SHA-256 in the archive's own `SHA256SUMS.txt`. |
| Install | No installer: extract anywhere and run `RBSB-Tower.x86_64` (+ `RBSB-Tower.pck`). Shano's current build is the `eaaffed7d29f` P3.1 test candidate, run from his Downloads folder with a desktop shortcut. |
| Menu entry | `install-desktop-entry.sh` writes `~/.local/share/applications/rbsb-tower.desktop`, pointing at **that** folder's binary, plus the icon. It must be re-run after moving to a new folder. |
| Game data | `~/.local/share/RBSB-Tower/` (`use_custom_user_dir`): `saves/slot_N.rbsbsave`, `.bak` (previous valid save), `.tmp` (interrupted save, ignored), `slot_N.v7-K.rbsbsave` (verified copies made before the first format-8 save, never deleted), and `settings.cfg`. `play-test-profile.sh` can redirect all of this with `XDG_DATA_HOME`. |
| Save safety | Atomic write (tmp, read back, validate, `.bak`, rename). Full validation before restoring. Older schemas are upgraded **in memory** on load and written only when the player saves. A newer schema is refused with "made by a newer version" and the file is left untouched. Formats in use: 7 (eaaffed and current) and 8 (current, only while a lift stands inside a lobby). |
| Settings | Key/value `settings.cfg`. Bad values fall back to defaults, and keys this version does not know are **dropped** when it saves settings. Rollback must therefore restore settings from the backup rather than trust an older version to keep them. |
| Network | None. The game makes no network request today. |

## 3. Threat and failure model

**Protected against**
- Corrupted, truncated or wrong-size downloads.
- Tampering in transit or on a mirror.
- The wrong artifact: another platform, a draft PR build or an unapproved candidate.
- Replay of an older genuine release as if it were new (a downgrade attack).
- Archive tricks: absolute paths, `..`, symlinks, hard links, device files, unexpected files.
- Disk full, power loss or a crash at any step.
- Two game instances, or an update started while the game runs.
- A new build that will not start.

**Not protected against**, stated plainly:
- Malware already running as Shano's user can change anything in his home folder, this install
  included. No user-level updater can prevent that.
- A compromise of the signing key. Key custody is **[D2]**.

## 4. Layout on disk (user-owned, no root) **[D1]**

Recommended install root: `~/.local/share/rbsb-tower-app/`. It is separate from the game data in
`~/.local/share/RBSB-Tower/`, so binaries and saves never share a folder.

```
~/.local/share/rbsb-tower-app/
  launcher/rbsb-tower           stable launcher (bash); the menu entry and desktop shortcut run this
  launcher/rbsb-tower.svg       stable icon path (refreshed from each version's icon)
  versions/0.2.0-dev-p3.1-eaaffed7d29f/   imported copy of Shano's current build (§9)
  versions/0.2.0-beta2-<commit>/          each version extracted, verified, made read-only
  current  -> versions/<id>     symlink; switched atomically (rename of a new symlink)
  previous -> versions/<id>     symlink to the last known-good version before `current`
  state/install.json            journal: versions, health, switch history, current step
  state/lock                    flock(1) lock: one game, launcher or update at a time
  state/downloads/*.part        incomplete downloads (deleted on recovery)
  state/staging/<id>.tmp/       extraction in progress (deleted on recovery)
~/.local/share/RBSB-Tower/      game data: UNCHANGED location
  saves/ ... settings.cfg       as today
  backups/<UTC time>-before-<version>/   verified snapshots (§6.1), never deleted automatically
```

- The **menu entry and Shano's desktop shortcut point at `launcher/rbsb-tower`**. Its path never
  changes again, so the shortcut and icon keep working across versions.
- Each `versions/<id>/` is made read-only after verification. A version is never modified in
  place; an update always adds a new folder.
- Everything lives on one filesystem, so `rename(2)` is atomic for the folder move and the symlink
  switch.

## 5. Trust: manifests, signatures and verification **[D2]**

### 5.1 Release source
- Updates come only from GitHub **Releases** of `shanebl030-glitch/RBSB-Tower`, and only releases
  that carry both `rbsb-update.json` and `rbsb-update.json.sig`.
- PR artifacts, workflow artifacts, branches, commits and the `wip-screenshots` branch are **never**
  consulted.
- Publishing a release that carries a manifest is the act of approval. It happens only with
  Shano's approval, as today.

### 5.2 Manifest (`rbsb-update.json`)
```json
{ "product": "RBSB-Tower", "channel": "beta", "platform": "linux-x86_64",
  "version": "0.2.0-beta2", "build_commit": "<40-hex>", "engine": "4.7.2-stable",
  "sequence": 3, "published_utc": "2027-01-10T09:00:00Z",
  "archive": { "name": "RBSB-Tower-...-linux-x86_64.tar.gz", "bytes": 123, "sha256": "<64-hex>",
               "unpacked_bytes": 456 },
  "files": { "RBSB-Tower.x86_64": { "sha256": "...", "bytes": 1, "mode": "0755" }, "...": {} },
  "saves": { "writes_formats": [7, 8], "reads_formats_up_to": 8 },
  "min_updater": 1, "notes": "plain text shown before download" }
```
- `sequence` increases with every published beta. The updater refuses a manifest whose sequence is
  not greater than the installed one. Going back is only possible through **rollback** to an
  installed version (§7), never by "updating" to an older release.
- `files` lists every file allowed in the archive, with its hash and mode. Anything else in the
  archive makes the update fail.
- `saves` lets the update dialog say truthfully which save formats the new version writes, and
  whether the current version could still open them after rollback.

### 5.3 Signature
**Recommended:** sign the manifest with a project RSA-3072 key (`openssl dgst -sha256 -sign`). The
game verifies with Godot's built-in `Crypto.verify` (SHA-256, RSA) against a public key compiled
into each release.
- No new dependency or licence: Godot `Crypto` and the existing toolchain.
- Integrity comes from the manifest's SHA-256 values; authenticity from the signature.
- The TLS connection to GitHub is a third layer, not the only one.

**Key custody [D2]:**
- **Recommended:** the private key stays offline on Shano's machine (or a USB stick). A
  `tools/sign-release.sh` script signs a manifest there, so neither Claude, CI nor GitHub ever
  holds it.
- **Alternative:** a GitHub Actions secret. This is more convenient, but a compromised repository
  could then publish signed updates.
- **Key rotation:** a release can carry the next public key, signed by the current key.
- **Lost key:** the next update is installed manually through the offline route (§8) with a
  checksum checked by hand, which re-establishes trust.

**Fallback if Shano prefers no key:** SHA-256 values from HTTPS release metadata only. That
protects against corruption but not a compromised account or repository. Not recommended.

### 5.4 Who verifies
- Verification runs in the **currently installed, already trusted** game (a headless mode,
  `--verify-update <dir>`, or the in-game dialog).
- New code is never executed until it has been verified and the user has approved it.
- The launcher repeats the cheap checks (sizes, SHA-256 with `sha256sum`) before switching, so a
  file changed after verification is caught.

## 6. Saves and settings

### 6.1 Backup snapshot before any new version opens the data
Before the **first start of every new version** (and before every restore and rollback), the
launcher copies the whole `saves/` folder and `settings.cfg` to
`~/.local/share/RBSB-Tower/backups/<UTC>-before-<version>/`. It then:
- writes `backup.json` recording, for each file, its size, SHA-256, save format, schema and game
  version (read from the file header without loading it), plus the "from" and "to" versions;
- re-reads every copy and compares it with the original. Any mismatch, or too little free space,
  **aborts the update** and leaves the current version and data untouched, with a clear message;
- makes the backup read-only;
- never deletes a backup automatically. Retention is **[D5]**; the recommendation is to keep all,
  show their total size, and let Shano delete chosen backups in the game, with confirmation.

### 6.2 Migration
- Unchanged principle: a newer version upgrades older saves **in memory** on load and writes them
  only when the player saves. The file on disk stays the original until then.
- The U3 rule ("copy before the first format-8 save") generalises to every schema increase. Before
  a version first overwrites a slot holding a lower format, it copies the file to
  `slot_N.pre-<new format>-K.rbsbsave`, reads it back, compares it byte for byte, and refuses to
  save if that fails. The existing `.v7-K` files stay valid and keep their names.
- So the original is never replaced during migration. It survives in the snapshot (§6.1) and in
  the per-slot copy, and the live slot changes only when Shano saves, as in normal play.
- If a newer version cannot migrate a save, it refuses with an explanation (as today). The slot is
  left untouched, and the dialog offers rollback to the previous version, which can still open it.

### 6.3 Settings
- `settings.cfg` is backed up with the saves.
- After a rollback, the launcher restores the `settings.cfg` from the snapshot taken before the
  newer version first ran, because an older version may have dropped newer keys when saving.
- A forward update keeps the current settings, which the newer version reads with safe defaults.

### 6.4 Rollback when progress was made in the newer version
Rollback switches the binary back and leaves the saves as they are, but it first checks each slot
against the older version's `reads_formats_up_to`:

| Slot after newer play | What rollback offers |
|---|---|
| Format the older version can read (e.g. 7) | Keep it: the older version opens it, and newer progress is kept. |
| Format the older version cannot read (e.g. 8 into the eaaffed build) | Restore that slot from the snapshot made before the newer version first ran (shows its day and time). The newer save is **moved aside, never deleted**, to `backups/<UTC>-set-aside-from-<newer>/`, and is offered back if Shano updates again. Or: cancel the rollback. |

- The dialog lists every slot with its tower day and time and what will happen to it.
- Nothing proceeds without confirmation, and a fresh snapshot is taken first (§6.1).
- No down-conversion is ever attempted.

## 7. The update and rollback flows

### 7.1 Check (network, user-initiated) **[D3]**
- **Menu > Updates…** has a **Check now** button: one HTTPS request to the GitHub Releases API for
  this repository.
- It sends no identifiers beyond what HTTPS requires (generic User-Agent `RBSB-Tower-Updater`), no
  telemetry, and no saved history beyond the last check time.
- **Recommended:** an optional "Check when the game starts" setting, **off by default** (the game's
  first network feature, per CLAUDE.md).
- A result appears only in the main menu or pause menu, never as an interruption during play.
  Offline or failure: "Could not check (no connection); the game works normally."

### 7.2 Download (approval 1)
The dialog shows the version, notes, download size, required free space and a save-compatibility
statement. A typical statement: "Your saves will be copied first. The new version reads your
format-7 saves. If you roll back after saving in it, slots it saves as format 8 will be restored
from the copy."

On **Download**:
1. Verify the manifest signature, platform, product, channel, sequence and `min_updater`.
2. **Free-space check:** archive + unpacked size + current save-folder size + 10 % margin, on that
   filesystem. If it fails, say exactly how much is needed.
3. Download to `state/downloads/<name>.part`, check size and SHA-256, then rename. Cancel at any
   time.
4. **Safe extraction** into `state/staging/<id>.tmp/`:
   - list the archive first with `tar -tvzf`;
   - reject absolute paths, `..`, symlinks, hard links, devices, FIFOs, and anything outside a
     single expected top folder or not listed in the manifest;
   - extract with `--no-same-owner --no-same-permissions`;
   - verify every file's hash and size against the manifest, and set modes from the manifest;
   - make the folder read-only and rename it to `versions/<id>`.

### 7.3 Apply (approval 2): "Update & restart" or "Next time I start"
- The game asks to save unsaved changes (the normal flow) and exits with a dedicated exit code.
- The **launcher** (which started the game and waits for it):
  1. takes `state/lock`;
  2. confirms no other instance holds it;
  3. re-checks the new version's file hashes;
  4. makes and verifies the backup snapshot (§6.1);
  5. switches: `ln -s versions/<new> current.new && mv -T current.new current`, and sets `previous`;
  6. journals each step in `install.json`;
  7. starts the new version with `--first-run-after-update`.
- An update is never applied while the game is running.

### 7.4 Health check and automatic recovery
- The new version must reach the main menu and write `state/healthy-<id>` within 60 s.
- If it exits abnormally or crashes before that, the launcher switches `current` back to `previous`
  and starts it. The old version then shows "The update to X did not start. You are back on Y.
  Your saves were not changed." (They were not: the new version had not saved yet.) Any data
  written in that window is still covered by the snapshot.
- After **three** health failures for the same version, the updater stops offering it.

### 7.5 Rollback (any time)
- **Menu > Updates… > Versions & backups** lists installed versions (current, previous, imported)
  and backups, each with date, version and save formats.
- **Switch to** a version runs the §6.4 checks and a snapshot, then the same atomic switch.
- **Restore backup…** restores chosen slots or all of them, after a snapshot of the current state.
- The launcher also has a terminal route that works even if no version starts:
  `rbsb-tower --rollback` and `rbsb-tower --list`.

### 7.6 Recovery on every launcher start
Before starting any game, the launcher:
- deletes `*.part` files and `staging/*.tmp` folders;
- checks that `current` points to a complete, verified version, and otherwise falls back to
  `previous`, then to any healthy version in the journal;
- completes or reverts an interrupted switch from the journal;
- reports what it did.

Every step is idempotent, so a power cut at any point leaves either the old or the new version
fully working, never a mixture.

### 7.7 Locking
- `state/lock` is held with `flock` by the launcher for the whole game session, and for every
  update or rollback step.
- A second launch says "RBSB-Tower is already running" and does not start a second instance.
  (Two instances writing the same slots would already be unsafe today.)
- The game itself refuses to apply or roll back while another process holds the lock.

## 8. Offline route
- **Menu > Updates… > Install from file…** (or `rbsb-tower --install-file <archive> <manifest>
  <sig>`) runs the same verification, staging, approval and switch, with no network.
- The three files can come from any computer or a USB stick.
- This is also the path for the very first install (§9), and for recovering trust after a key
  problem: the checksum is compared by hand against a published value.

## 9. Moving Shano's current setup (bootstrap from `eaaffed7d29f`)
The first build with the updater is installed **once by hand**:
1. Shano extracts it and runs `./install.sh`. No sudo; it explains each step and asks before
   changing anything.
2. It creates `~/.local/share/rbsb-tower-app/`, verifies and copies itself into `versions/`, and
   writes the launcher.
3. **Imports a copy of the `eaaffed7d29f` folder [D6].** The script asks for its location
   (defaulting to Downloads if found), verifies it against that candidate's published
   `SHA256SUMS.txt`, and copies it into `versions/` as a rollback target. The original folder in
   Downloads is **not touched**.
4. Takes the first verified backup snapshot of `~/.local/share/RBSB-Tower/`.
5. **Desktop shortcut and menu entry [D4]:**
   - points the menu entry at the stable launcher;
   - offers to update Shano's existing desktop shortcut in place, keeping a copy of the old
     `.desktop` file;
   - the icon is the stable `launcher/rbsb-tower.svg` (refreshed from each version, so a future
     final icon carries over).
6. Starts the new version through the launcher (the health check applies from the first run).

His format-7 saves open unchanged in the new version, which reads formats ≤ 8. Rolling back to the
imported eaaffed build follows §6.4.

## 10. Failure behaviour (what Shano sees; the installed version always keeps working)

| Situation | Behaviour |
|---|---|
| No network / timeout / GitHub error | "Could not check or download (reason). The game works normally." Nothing changed. |
| Partial download, wrong size or hash | File deleted. "The download was damaged; nothing was installed." Retry offered. |
| Bad or missing signature, other product/platform/channel | "This update could not be verified and was not installed." No retry against the same files. |
| Sequence not newer (replay) | "This is not newer than your version." Not offered. |
| Unsafe archive entry / file not in manifest | Staging deleted. "The package contains unexpected files; not installed." |
| Not enough space (download, unpack or backup) | Exact numbers shown. Nothing partial left behind. |
| Backup copy mismatch | Update aborted before the switch. Current version and data untouched. |
| Power loss or crash mid-step | Next launch: journal recovery (§7.6). Old or new version complete, never mixed. |
| Second instance / concurrent update | Refused with a message (§7.7). |
| New version fails to start | Automatic return to the previous version, with an explanation (§7.4). |
| New version cannot open a save | Refusal with reason. Slot untouched. Rollback offered. |
| `current` broken or missing | Launcher falls back to `previous` or another healthy version, and says so. |
| Shano declines at any prompt | Nothing changes. Downloaded and verified files may be kept for later or deleted, his choice. |

## 11. Acceptance tests (isolated, on copies only)
Every test runs in a throwaway sandbox (`HOME` and `XDG_DATA_HOME` pointing into a temporary
folder) on **copies** of saves. Signing uses a **test key** generated for the test run; the real key
never appears in the repository or CI. Downloads come from a local fixture server or `file://`, not
GitHub.

**Trust and packages**
1. A genuine manifest and archive verify. Each of the following refuses with the right message and
   no change: one flipped bit in the archive, manifest or signature; a wrong key; another platform;
   a lower or equal sequence; `min_updater` too high.
2. Malicious archives are refused before any file lands outside staging: absolute path, `..`,
   symlink, hard link, device or FIFO, an extra file, a missing file, a wrong mode.

**Interruptions and recovery**
3. Free space: a small loop-mounted or quota folder that fails at download, at unpack and at
   backup. Each leaves nothing partial and the current version working.
4. Interruption at **every** journal step: kill the launcher between steps, then relaunch. The
   result is always one complete version, and the journal is consistent.
5. Locking: a second launcher while the game runs is refused; an update while the game runs is
   refused.
6. A deliberately broken staged build (crashes on start) triggers automatic return to the previous
   version, saves are byte-identical, and the version is no longer offered after three failures.

**Saves and settings**
7. Snapshots: every file is copied and verified, `backup.json` is correct, the folder is read-only,
   nothing is ever deleted; a corrupted copy aborts the update.
8. **Upgrade from the real `eaaffed7d29f` candidate:**
   - copies of a large populated tower with mid-journey passengers, three slots, `.bak` files and
     settings (UI scale, frame cap, vsync, fullscreen) are opened by the new version;
   - the state matches the eaaffed state after the documented migration;
   - save, reload and continue for a game day gives the same simulation as continuing without the
     save/load;
   - the originals are byte-identical in the snapshot.
9. **Rollback after newer progress:**
   - a slot saved as format 8 is restored from the snapshot when rolling back to eaaffed;
   - the newer file is set aside, not deleted, and is offered again on re-update;
   - a format-7 slot is kept with its newer progress;
   - settings are restored from the snapshot.
10. Per-slot `pre-<format>-K` copies are made, verified and never overwritten; a failed copy refuses
    the save and leaves the slot untouched.

**Desktop, offline and network**
11. Desktop: the menu entry and desktop shortcut point at the stable launcher before and after two
    successive updates and a rollback; the icon path is unchanged; an existing shortcut not created
    by us is not changed without consent (backup kept).
12. Offline: the whole update works through "Install from file" with networking disabled; normal
    play works with no network at every stage.
13. Network off by default: no request is made unless Check now is pressed (or the opt-in is set).
    A test asserts zero requests on startup with default settings.

**Evidence**
14. Real-game evidence:
    - screenshots and a short clip of: the Updates dialog, the download, Update & restart, the
      health check, and reopening the **same save** on the new version;
    - a forced rollback with the §6.4 dialog;
    - run on the software renderer here; **Shano's real Mint machine for final acceptance**.

## 12. Decisions for Shano

| # | Decision | Recommendation |
|---|---|---|
| D1 | Install root | `~/.local/share/rbsb-tower-app/` (data stays in `~/.local/share/RBSB-Tower/`). |
| D2 | Authenticity | Signed manifest with a project RSA-3072 key. The private key is offline with Shano and signing is done by a script on his machine; CI never holds it. |
| D3 | Network | Manual **Check now** only, plus an optional "check at start" setting, off by default. |
| D4 | Desktop shortcut | Update Shano's existing desktop shortcut and menu entry to the stable launcher, with consent and a backup of the old file. |
| D5 | Backup retention | Keep all. Show total size; delete only on Shano's request. |
| D6 | eaaffed rollback | Import a verified copy into `versions/`; leave the Downloads folder untouched. |
| D7 | Release channel | GitHub pre-releases tagged `beta-<n>`. Each publish is approved by Shano. |
| D8 | Health-check timeout | 60 s to reach the main menu (slow first start with a large tower allowed for). |

## 13. Staged implementation plan (after approval; each stage tests first, with James's QA)

| Stage | Content | Network? |
|---|---|---|
| SU1 | Manifest format; signing script (test key in tests); verifier in the game (`--verify-update`); safe-extraction checker; tests 1–2. | no |
| SU2 | Stable layout; launcher (lock, journal, atomic switch, health check, recovery, `--rollback`/`--list`); bootstrap `install.sh` with eaaffed import and desktop handling; tests 3–6 and 11. | no |
| SU3 | Snapshots, generalised per-slot pre-format copies, set-aside, restore and rollback dialogs; tests 7–10. | no |
| SU4 | Updates dialog with **Install from file** (offline route complete); test 12; evidence. | no |
| SU5 | Check now / download over HTTPS (opt-in start check); test 13. | **yes** |
| SU6 | End-to-end acceptance: real eaaffed upgrade on copies, clip, Shano's hardware run. | fixture only |

- The offline stages (SU1–SU4) deliver a complete, safe update path on their own. The network
  stage (SU5) can be deferred or dropped without weakening anything else.
- No new dependency is required: bash, coreutils, tar, `flock` (util-linux) and `sha256sum` are
  standard on Linux Mint, and Godot's built-in `Crypto` covers verification. `openssl` is needed
  only on the machine that signs.
- Limits of this design: it does not protect against malware already running as the user, and it
  has not been tried on Shano's machine. Every claim above is a design intention until the tests
  in §11 pass.
