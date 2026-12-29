# PKG3: install an update from a file (evidence)

- `*-installed.png`, `qa-pkg3-updates-installed.json`: the **exported, installed** test-key beta1
  package (`/opt/rbsb-tower-beta`, built from de2f2b8 in a clean worktree with official Godot 4.7.2),
  run as an ordinary user with the real `dpkg-query`, the real trust file and a signed beta2 in
  `~/Downloads`. No simulation. The QA run uses its own empty save folder, so it lists no saves.
- the other PNGs: the same flow on a development build with the hand-off simulated
  (`--qa-simulate-handoff`), so the progress and done dialogs can be shown. Real `pkexec` never runs in QA.
- Test keys only (generated per run, kept out of the repository). No release key exists yet.

Created By Shane BlackbuRn
