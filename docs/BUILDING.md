# Building, running and testing RBSB-Tower

## Pinned toolchain

| Item | Version |
|---|---|
| Engine | **Godot 4.7.2-stable** (standard build, GDScript only — no .NET) |
| Renderer | **Compatibility** (OpenGL 3.3 / OpenGL ES 3.0) on desktop |
| Export templates | Godot 4.7.2-stable official templates (`linux_release.x86_64`) |
| Target platform | **Linux Mint, x86-64** (the only target; Windows is out of scope by owner decision, 2026-12-19) |
| Third-party code/plugins | None |

The Compatibility renderer was chosen because RBSB-Tower is a 2D game: it runs on the widest range of
Linux Mint hardware (including older integrated GPUs and Mesa drivers) and needs no Vulkan. Renderer
choice for GPU-accelerated 4K is being re-evaluated with real-hardware measurements (see the PR discussion).

`tools/build.sh` refuses to export with any other engine version.

## Run from source (Linux Mint)

1. Install Godot 4.7.2-stable from <https://godotengine.org/download/archive/4.7.2-stable/>
   (`Godot_v4.7.2-stable_linux.x86_64`).
   Verify the download against the release's `SHA512-SUMS.txt`.
2. Clone the repository. No internet connection is needed after this point.
3. Run the game:
   ```bash
   godot --path /path/to/RBSB-Tower
   ```
   or open `project.godot` in the editor and press **F5**.

The first launch imports the project (creates the ignored `.godot/` cache), which takes a few seconds.

## Automated tests

```bash
tools/run_tests.sh          # unit + integration tests (headless), writes test-output/test-results.json
tools/smoke_headless.sh     # boots the real main scene headless for 300 frames, fails on any error
tools/persist_check.sh      # saves in one process, restores in a fresh process, compares exactly
```

Set `GODOT=/path/to/godot` if the binary isn't on `PATH` as `godot`. Filter tests with
`tools/run_tests.sh -- --filter=test_save`.

The runner fails a test if its assertions fail, if it makes no assertions, **or if the engine logs any
error while it runs**.

## Release exports

Install the 4.7.2 export templates (Editor → Manage Export Templates, or extract the official `.tpz`
into `~/.local/share/godot/export_templates/4.7.2.stable/`), then:

```bash
tools/build.sh            # build/linux/RBSB-Tower.x86_64 + RBSB-Tower.pck
```

The `.pck` file must stay next to the executable.

### Reproducibility

Two exports of the same commit with Godot 4.7.2 produce byte-identical files (checked with both the
official `Godot_v4.7.2-stable_linux.x86_64` editor and the nixpkgs build of the same engine commit, and
re-checked by CI on every run). Scene files must give every node a fixed `unique_id=`; a node without one is
given a random id on each export, which used to make every `.pck` different
(`tests/unit/test_project_files.gd` enforces this).

### Test-candidate packages

```bash
tools/build.sh && tools/package.sh
```

writes, into `dist/`:

- `RBSB-Tower-<version>-candidate-<commit>-linux-x86_64.tar.gz`
- `SHA256SUMS.txt`

The archive holds the executable, the `.pck`, `CHANGELOG.md`, a plain-text `README.txt` (run, install,
update, rollback and uninstall steps, plus what has and hasn't been tested) and its own `SHA256SUMS.txt`.
It is byte-reproducible: file order, ownership and timestamps (the commit time) are fixed.
CI uploads `dist/` as the artifact `rbsb-tower-test-candidate-<full commit sha>` on every run. These are
test candidates for Shano, **not releases**.

### Beta Debian package (PKG1)
```bash
tools/build.sh
tools/deb.sh --beta 7            # dist/deb/rbsb-tower-beta_0.2.0~beta7_amd64.deb (+ .sha256, PACKAGE-INFO.txt)
```
- The package installs the game in `/opt/rbsb-tower-beta`, the launch command
  `/usr/games/rbsb-tower-beta`, the menu entry "RBSB-Tower (Beta)" and the icon.
- Saves and settings live in `~/.local/share/RBSB-Tower-Beta`. Installing, upgrading,
  removing or purging the package never touches that folder.
- `--private-atlases` adds the git-ignored private people sprites and writes a `*.PRIVATE.deb`,
  for private betas only. Never attach one to GitHub or CI.
- Lifecycle test, on a throwaway system only: `RBSB_DEB_TEST_DISPOSABLE=1
  tools/tests/test_deb_lifecycle.sh OLD.deb NEW.deb SAVE`. Make SAVE with
  `godot --headless --path . --script res://tools/make_named_save.gd -- --dir=/abs/folder`.
  The test also imports SAVE from a synthetic standalone profile through the installed game's menu
  (PKG2).
- Import QA from source (PKG2): `xvfb-run -a <godot> --path . -- --qa=pkg-import
  --qa-import-from=/abs/profile --qa-find=Ross,Sam,Michele --qa-out=dir`. The profile folder must
  hold `saves/slot_1.rbsbsave`; it is only read, and the import goes into the run's own folder.

## In-game QA scenarios (real exported build)

The shipped game has a QA driver that is **only** enabled by explicit command-line arguments after `--`.
It uses an isolated, temporary data folder and never touches player saves.

```bash
B=build/linux/RBSB-Tower.x86_64
$B --resolution 1920x1080 -- --qa=smoke       --qa-out=$PWD/test-output/smoke
$B --resolution 1920x1080 -- --qa=screenshots --qa-out=$PWD/test-output/screens --qa-tag=1920x1080
$B --resolution 1920x1080 -- --qa=soak --qa-minutes=30 --qa-out=$PWD/test-output/soak
# large-tower soak: grows to ~170 rooms (with extra starting capital for the QA run only)
$B --resolution 1920x1080 -- --qa=soak --qa-minutes=30 --qa-soak-rooms=170 --qa-capital=60000000 --qa-out=$PWD/test-output/soak-large
$B --resolution 1920x1080 -- --qa=benchmark --qa-seconds=60 --qa-out=$PWD/test-output/bench
$B --resolution 1920x1080 -- --qa=hints       --qa-out=$PWD/test-output/hints   # hover hints x every action
tools/qa_screens.sh       # screenshots + layout checks at all five acceptance resolutions (uses Xvfb)
```

Each scenario writes a JSON report and exits with code 0 (pass) or 1 (fail). On a machine without a
display, prefix commands with `xvfb-run -a -s "-screen 0 1920x1080x24"`.

## Install, update, uninstall and rollback (Linux)

*No release has been published yet. These steps apply to the CI test-candidate archives now, and to
builds once Shano approves a release.*

- **Install:** extract the release archive anywhere (e.g. `~/Games/RBSB-Tower-0.1.0/`), keep the `.x86_64`
  and `.pck` together, `chmod +x RBSB-Tower.x86_64`, run it.
- **Update:** extract the new version into a new folder; keep the old folder until you're satisfied.
- **Rollback:** run the previous version's folder. Saves are stored separately (see `docs/SAVES.md`);
  back them up before switching versions, because an older version refuses saves made by a newer format.
- **Uninstall:** delete the game folder. Optionally delete `~/.local/share/RBSB-Tower/` (this removes your
  saves and settings).

