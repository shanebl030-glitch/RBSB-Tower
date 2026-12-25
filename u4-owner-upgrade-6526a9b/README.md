# Owner upgrade rehearsal: old beta's test profile → U4 candidate's test profile

Created By Shane BlackbuRn

For James's review 8061732211 and Shano's 8061782515. Run on the packaged candidate
`RBSB-Tower-0.2.0-dev-u4-beta-candidate-6526a9b8ce24-linux-x86_64.tar.gz` (commit 6526a9b), in a
throwaway home. **No real save was used or uploaded.**

**The layout copies Shano's real setup:**
- The old b393040 beta is extracted in `~/Games/RBSB-Tower-builds/` with its real executable, pack and
  `play-test-profile.sh`. A desktop shortcut starts that launcher.
- His current tower is in that build's `test-profile/`. Here it is a synthetic save written by
  the old build itself with its default rules: Day 3 · 13:20, $1,393,740.
- A different, stale tower is in the normal profile `~/.local/share/RBSB-Tower`: a v0.1.0 save,
  Day 1, $1,777,500.

**Result: 25 of 25 checks passed** (`transcript.txt`; `~` is the throwaway home):
- `find-my-saves.sh` lists the old build's test profile first, with the day and balance read by
  the game. It shows the stale normal-profile tower separately, and says the desktop shortcut
  opens the old build's test profile.
- Without `--from`, backup and copy refuse and make nothing.
- `backup-my-saves.sh --from OLD` saves the old build's test profile byte for byte (mode 600, with
  a matching .sha256). Its MANIFEST names the folder to restore into.
- `copy-saves-to-test-profile.sh --from OLD` shows the slot and asks. After **y**, the copy is
  exact. The candidate loads it with the same day and balance, builds a lift through the
  offices, and saves format 9 with a `pre-9` copy.
- The old build refuses that format 9 file ("made by a newer version") without changing it. It
  still loads its own tower, which is unchanged.
- The packaged smoke run passes through `play-test-profile.sh`.
- `install-desktop-entry.sh --test-profile` points the menu entry at the candidate's test profile,
  and `find-my-saves.sh` reports that. `--remove` takes it away.
- **Unchanged, file by file:** the old build's test profile, executable, pack and launcher; the
  normal profile; the desktop shortcut.
- The documented full restore into the old build's test profile gives back every file byte for
  byte.

**Files:** `owner_transition.sh` (the rehearsal), `make_owner_like_save.gd` (run with the old
build's pack) and `owner_step.gd` (loading and saving with default rules).
