# QA report — RBSB-Tower v0.1.0 (draft, for independent review)

Created By Shane BlackbuRn

This report records what was actually run, on what, and what was not. A test that was not run is
reported as NOT RUN, never as a pass. It is the developer's self-assessment; independent QA and
Shano's approval are still required.

## Build under test

| Item | Value |
|---|---|
| Branch | `feature/0.1.0-foundation` |
| Code commit | `c97ca78` (`c97ca78e9266437a7be2521d51c8547f7179e453`). Later commits on the branch change only documentation; the final commit and its CI run are named in PR #2. |
| Engine | Godot 4.7.2-stable. Local exports use the nixpkgs editor build; CI uses the official editor (SHA-512 verified). Both use the official 4.7.2 export templates, and **both now produce byte-identical files** (see "Build reproducibility"). |
| Renderer | Compatibility (`gl_compatibility`, OpenGL 3.3 / GLES3 class) |
| Test machine | Cloud container: Intel Xeon @ 2.30 GHz, 4 threads, Ubuntu 24.04.5 LTS, no GPU. Rendering via Xvfb + Mesa 25.2.8 llvmpipe (LLVM 20.1.2), i.e. **software** OpenGL 4.5 |
| CI runner | GitHub Actions `ubuntu-24.04` (runner image 20261111.635). CI checks out and prints the exact pushed commit (not GitHub's temporary merge commit). |

SHA-256 of the exported files for `c97ca78` (identical locally and in CI run
[50476049966](https://github.com/shanebl030-glitch/RBSB-Tower/actions/runs/50476049966)):

```
1e00b5179fed5b5a49dcd5e44e8f110f4ad80889bf389d9600ae5ef916a4a8c3  linux/RBSB-Tower.pck
d9f79ab89b5ae369aeed11c6052d402e8218cd503bf85b4a235f9c30c46a7c63  linux/RBSB-Tower.x86_64
d34d36f3be1a6c49c56525ae86469b92e4f417ddf0b43cf00dd80c385c4b0562  windows/RBSB-Tower.exe
1e00b5179fed5b5a49dcd5e44e8f110f4ad80889bf389d9600ae5ef916a4a8c3  windows/RBSB-Tower.pck
```

The `.x86_64`/`.exe` files are the unmodified official export templates. These are review builds,
not a release.

## Review round 3 (after James's independent test, 2026-12-19)

- **Platform scope:** Shano made Linux Mint (x86-64) the only target. Windows exports, CI templates
  and the Windows candidate were removed. Windows results below are historical: the Windows build was
  produced but never run, and it is no longer a gate.
- **Test fixture isolation** (James saw three save-store failures in a reused profile): fixtures now
  live in `user://test_runs/<pid>`, emptied before the first test and deleted afterwards. Evidence:
  on the previous commit, 3 rounds of two concurrent full-suite runs gave 3 failing runs out of 6.
  With the change, the same 3 rounds gave 6 of 6 passing.
- **Save hardening** (James's source finding): `save_slot` step 3 read an existing slot fully before
  checking its size. All save-file reads now go through one size-checked reader. Two regression tests
  cover this. One saves over a sparse >4 MiB invalid slot: the save succeeds, the valid backup is kept,
  and no file larger than the limit is read. The other is a source guard that fails if a direct read is
  reintroduced (verified by reintroducing it).
- Results after these changes are in the PR #2 comment for the new commit. The measurements below
  were taken on `c97ca78`. The round 3 changes touch only test fixtures, the save reader, build/CI
  scope and docs, not rendering, so the soak and benchmark were not repeated.

## Quality gates (docs/QUALITY.md)

| Gate | Result | Evidence / notes |
|---|---|---|
| Architecture | PASS (self-assessed) | `src/core` (deterministic rules/state, no nodes or rendering), `src/persistence` (codec + atomic store), `src/presentation`, `src/ui`, `src/app`. Boundaries in `docs/ARCHITECTURE.md`. Awaiting independent review. |
| Functional | PASS (self-assessed) | Each acceptance criterion below. No control is shown that does not work; income/people/elevators are explicitly labelled as later milestones. |
| Automated | PASS | 79 passed, 0 failed, 0 skipped, 963 checks, locally and in CI on `c97ca78`; headless smoke, cross-process save check, exported-build smoke, hover-hint matrix, export reproducibility and packaged-candidate smoke all PASS in CI. |
| Regression | PASS | Every fix in this report has a test that was confirmed to fail without the fix (see "Defects"). Full suite re-run after each change. |
| Persistence | PASS | Round trip, cross-process relaunch, corrupt/truncated/oversized/wrong-format/newer-version/checksum/ledger rejection, interrupted-write simulation after each of the 3 write steps, backup protection; plus thousands of verified save→reload cycles in the soaks below. Schema 1 is the first format, so no real migration exists yet; the migration mechanism is tested with a temporary hypothetical schema-0 migration. See `docs/SAVES.md`. |
| UI | PASS on virtual display; real monitors NOT RUN | Screenshots + automated layout checks at all 5 acceptance resolutions, runtime resize and fullscreen toggle, hover-hint placement. High-DPI scaling NOT RUN. |
| Performance | PARTIAL | Repeatable benchmark, before/after measured back-to-back, but only on a software renderer. **GPU performance and 60 FPS on typical hardware are NOT verified.** |
| Reliability | PASS (virtual display) | 30-minute large-tower soak (~170 rooms) and 30-minute small-tower soak (below). |
| Security/privacy | PASS | No network code, telemetry or accounts. No secrets, saves or binaries committed. Provenance in `docs/ASSETS.md` (no third-party art, audio or plugins). |
| Packaging | Linux PARTIAL, Windows NOT RUN | Versioned, checksummed, byte-reproducible test-candidate archives built and smoke-tested (extracted, `sha256sum -c`, launched) in CI. Not run on Linux Mint or a real desktop. Windows archive produced but never launched. |
| Review | PENDING | Independent QA/code review (ChatGPT) and Shano's approval outstanding. |

## Acceptance criteria (docs/MILESTONE-0.1.0.md)

| Criterion | Result | Evidence |
|---|---|---|
| Fresh clone runs offline from documented instructions | PASS (CI + local) | CI clones and runs tests/exports with only the engine downloaded; game makes no network calls. `docs/BUILDING.md`. |
| Construct, demolish, zoom, navigate; invalid placements rejected without changing money/structures | PASS | `test_tower_state` (overlap, bounds, floor rules, support, funds — each asserts unchanged balance/rooms), `test_game_flow` drives real mouse/keyboard input. |
| Save, close, relaunch, load restores exact layout and balance; bad saves fail safely | PASS | `tools/persist_check.sh` (two separate processes; also verified to fail on a tampered save), `test_save_close_relaunch_load_restores_exactly`, `test_save_codec`, `test_save_store`. |
| No crash/unhandled error in a 30-minute Linux session | PASS (Ubuntu 24.04, Xvfb) | Scripted 30-minute soaks, see below. A manual session on a real Linux Mint desktop is NOT RUN. |
| UI at 1024×768, 1280×1024, 1600×1200, 1920×1080, 3840×2160 | PASS (virtual display) | All five actually run, results below. |
| Unit/integration tests, headless smoke, screenshots, benchmark | PASS | Commands below. |
| Linux native build + reproducible instructions | PASS (Ubuntu 24.04 / Xvfb) | `tools/build.sh`, `tools/package.sh`, CI. Linux Mint itself NOT RUN. |
| Windows build/test or explicitly pending | Build produced; **test pending** | Not launched on Windows. |
| Draft PR + factual QA report | This document | No tag or release made. |

## Commands and results (code commit `c97ca78`)

```bash
tools/run_tests.sh        # RESULT: 79 passed, 0 failed, 0 skipped, 963 checks
tools/smoke_headless.sh   # SMOKE PASS: main scene booted headless for 300 frames without errors
tools/persist_check.sh    # PERSIST CHECK PASS
tools/build.sh all        # exports + build/SHA256SUMS.txt (hashes above)
tools/package.sh          # dist/ test-candidate archives + SHA256SUMS.txt
tools/qa_screens.sh       # QA screenshots: PASS at all 5 resolutions
build/linux/RBSB-Tower.x86_64 -- --qa=hints   # QA hints: PASS (11 buttons x 14 actions, 0 engine errors)
```

## Build reproducibility (review item 4)

**Root cause of the local/CI `.pck` mismatch (proven):** two exports of the *same* commit never
matched, even with the same editor binary. Parsing the pack index showed exactly one file differing:
the binary conversion of `src/app/main.tscn` (4 bytes in its `node_ids` table, plus that file's MD5 in
the index). Godot 4.7 stores a `unique_id` for each scene node; the hand-written `main.tscn` root node
had none, so the exporter generated a random one on every export. It was not a nixpkgs-vs-official
editor difference.

Fix: the node now has a fixed `unique_id`. Verification:

- Two exports with the official `Godot_v4.7.2-stable_linux.x86_64` (SHA-512 verified) and two with the
  nixpkgs build, all from a clean `git archive`: all four packs identical.
- Local and CI packs and archives for the same commit are identical (e.g. `74148d5`: pack
  `ff3ec7d9…`, Linux archive `f6719a25…` in both; `c97ca78`: pack `1e00b517…` in both).
- CI now re-exports and `cmp`s pack and executable on every run.
- `test_every_scene_node_has_a_stable_unique_id` fails without the fix.

## Test-candidate packages

`tools/package.sh` produces `RBSB-Tower-0.1.0-candidate-<commit>-linux-x86_64.tar.gz` and
`…-windows-x86_64.zip` with the game, `README.txt` (run, verify, install/update, rollback, uninstall,
tested vs NOT RUN), `CHANGELOG.md` and an inner `SHA256SUMS.txt`; `dist/SHA256SUMS.txt` covers the
archives. Archives are byte-reproducible (fixed order, ownership and commit timestamp). CI extracts the
Linux archive, runs `sha256sum -c` and the in-game smoke scenario from the extracted folder, then
uploads `dist/` as `rbsb-tower-test-candidate-<full sha>` (30-day retention). This environment cannot
download CI artifacts, so the archive hashes were compared against a local `tools/package.sh` run of
the same commit; they match.

### Resolution checks (exported build, Xvfb, official template)

Run on the exported build of `c97ca78` with `tools/qa_screens.sh` (11 screenshots + layout checks
per resolution; 0 engine errors at every resolution):

| Screen | Logical UI size | Screenshots + layout | Hover hint inside window | Runtime resize 1024×720 / 1500×1000 | Fullscreen on/off |
|---|---|---|---|---|---|
| 1024×768 | 1024×768 | PASS | PASS | PASS | PASS |
| 1280×1024 | 1024×819 | PASS | PASS | PASS | PASS |
| 1600×1200 | 1024×768 | PASS | PASS | PASS | PASS |
| 1920×1080 | 1280×720 | PASS | PASS | PASS | PASS |
| 3840×2160 | 1280×720 | PASS | PASS | PASS | PASS |

Automated layout checks (scope is limited): every visible button in the UI layer lies fully
inside the window; during play the top bar, build bar and info panel do not overlap; tool-button
labels are not clipped; the hover hint lies inside the window. Everything else (readability, spacing,
dialogs) was checked by eye on the captured screenshots. Xvfb has no window manager, so window
decorations, DPI scaling and multi-monitor behaviour were not exercised. Representative captures are
in `docs/screenshots/`.

## Performance benchmark (review item 2)

`RBSB-Tower.x86_64 --resolution <WxH> -- --qa=benchmark --qa-seconds=60` — dense tower of 158 rooms,
fixed camera path, vsync off, Xvfb + llvmpipe (software rendering) on the machine above. The two
builds were run **back-to-back, alternating, in one session** so the comparison is fair:
`db07022` (the build reviewed on 2026-12-19) versus `ac93348` (same game code as `c97ca78`).

| Resolution | Build | Frames | Avg | p50 | p95 | p99 | Max | Avg FPS | Draw calls | Canvas items | RSS |
|---|---|---|---|---|---|---|---|---|---|---|---|
| 1920×1080 | db07022 | 1005 | 59.7 ms | 55.0 | 88.4 | 99.2 | 114.8 | 16.7 | 1443 | 2877 | 309 MB |
| 1920×1080 | ac93348 | 1241 | **48.4 ms** | 47.3 | **63.6** | 70.5 | 81.8 | 20.7 | **307** | 746 | **264 MB** |
| 1280×720 | db07022 | 1664 | 36.1 ms | 33.0 | 58.5 | 64.7 | 74.8 | 27.7 | 1443 | 2876 | 295 MB |
| 1280×720 | ac93348 | 2095 | **28.6 ms** | 27.2 | **41.2** | 47.1 | 53.3 | 34.9 | **307** | 746 | **245 MB** |

Change at 1080p: average −19%, p95 −28%, max −29%, draw calls −79%, RSS −45 MB. At 720p: average
−21%, p95 −30%. (Absolute numbers vary between sessions on this shared machine: the same `db07022`
build measured 50.0 ms at 1080p in an earlier session, which is why only same-session comparisons
are used.)

What changed: room animation layers, ground and structure are recorded into single vertex-coloured
meshes like the room art; the backdrop fills only what is visible. A per-layer profile (`--qa-hide`)
showed rooms are the dominant cost (hiding them halves frame time) and that cost scales with pixels
(720p vs 1080p), i.e. on llvmpipe the remaining cost is mostly pixel fill of overlapping room art.
In the new build, render time measured by the engine is about 29 ms CPU-side and 37 ms "GPU" at 1080p;
on llvmpipe the "GPU" is the CPU, so neither says anything about real GPUs. **GPU performance has not
been measured.**

## Reliability soaks (review item 3)

### Large tower, 30 minutes

`RBSB-Tower.x86_64 --resolution 1920x1080 -- --qa=soak --qa-minutes=30 --qa-soak-rooms=170 --qa-capital=60000000`
on the exported build of `c97ca78` (hashes above; identical to CI's). The soak builds valid rooms by
real tool-button presses and mouse clicks until about 170 rooms, then keeps the tower at that size
while mixing construction and demolition (by click), undo/redo, camera wheel/keys/reset, HUD and
modal clicks, and save → reload verification. Extra capital is a QA-only argument; rules are
otherwise unchanged.

**PASS**, exit code 0, no script or engine errors (the only console messages are the container's
expected "no audio device" and "V-Sync not supported" fallbacks).

| Measure | Value |
|---|---|
| Duration | 30 minutes, 28,217 frames, one action per frame |
| Tower size | target 170; reached 169 rooms in minute 5, then held 169–182 (max 182, final 170) |
| Real input pushed through the UI | 3,534 builds and 2,579 demolitions by tool-button press + mouse click, 1,347 undo presses, plus redo, camera wheel/keys/reset, HUD clicks and clicks behind modals |
| Save → reload verifications | 1,445 saves and 1,488 loads of the large tower, each compared exactly; tower invariants, ledger and view/state room counts checked after every action |
| Memory (RSS) | 255.8 MB at start, 302.0 MB peak (single sample), 276.6 MB at end; once the tower was full (minutes 6–29) every per-minute sample was 275.3–285.4 MB, with no upward trend |
| Scene nodes | 248 (63 rooms) → about 470 at full size, steady 462–494 from minute 6 to 29 |
| Frame time (software rendering, whole run) | avg 46.0 ms, p50 40.4, p95 85.4, p99 133.0, max 151.5 ms |
| Per-minute frame time once full | avg 41.5–50.1 ms; p95 60.8–126.0 ms; max 130.8–151.5 ms |
| Errors | 0 for every minute (per-minute error counter in `soak-report.json`) |

The p95/max values are frames in which a whole 170-room tower is reloaded or rooms are rebuilt; on
software rendering these take up to ~150 ms. They are not stalls in normal play, but long-frame
behaviour on real hardware still needs measuring.

The first 30-minute large-tower run (build `a4b3dc1`, otherwise the same scenario) reached the same
size and memory profile but **failed** on one pair of tooltip engine errors at action 16,080; that
led to the tooltip defect below. This rerun is on the fixed build.

### Small tower, 30 minutes (earlier run, `db07022`)

PASS: 26,502 actions, 1,291 saves / 1,315 loads verified, RSS 259→264→260 MB, at most 3 rooms
(random placements). Kept for history; the large-tower soak above supersedes it for tower size.

## Defects found and fixed

During this review round (each with a test that fails without the fix):

- **Intermittent "Invalid polygon data, triangulation failed"** (review item 1, root cause proven).
  Godot re-triangulates every polygon in absolute float32 coordinates; tiny or thin shapes away from
  the origin can flip winding and be rejected. The real trigger was the clipped lobby floor-sheen
  slivers (84 of 444,000 swept positions, e.g. `[(190,88),(189.928,88),(190,87.973)]`, which fails at
  its position, passes at the origin, and fails at 321 of 1,000 random offsets). The earlier
  `fc278f8` zero-area guards were irrelevant and were removed. Fix: all filled shapes go through
  `Paint.polygon()`, which skips invisible slivers (< 0.05 px²) and triangulates in local
  coordinates. Tests: a 400,000+ position sweep that fails against the old clipping code (168
  rejected submissions); a test proving the engine triangulator is precision-sensitive; a real
  CanvasItem drawing those shapes without error; a source scan that no code bypasses `Paint`.
  Fixed in `1e25125`.
- **Engine errors on every tooltip close in release builds.** Found by the first large-tower soak
  (one occurrence at action 16,080) and then a hover matrix that showed every button tooltip logs
  "Attempt to disconnect a nonexistent connection" (root Window `focus_entered`/`tree_exited`) twice
  when it closes. Reproduced with a ~20-line standalone project: the **official Godot 4.7.2 release
  export template** logs it on every tooltip close; the debug template and the editor do not, which is
  why the editor-run test suite never saw it. Root-window connection counts and object counts were
  unchanged, so the effect was log noise, not a leak. I found no upstream report. Workaround: the game
  draws its own hover hints (`src/ui/hover_tip.gd`, same delay and hide rules, respects modals, text
  also used as the accessibility description) and never creates engine tooltip popups. Tests:
  integration test, source guard, and the `--qa=hints` matrix on the exported release build (in CI).
- **Simulated wheel input in the QA harness** sent presses without releases, which left a HUD button
  holding mouse focus (stray tooltip plus the error above). Real mice send pairs; harness fixed, with
  a test that fails if the release is removed. Not a game defect.
- **Dialog closed in the same frame it opened** logged a `grab_focus` error from its deferred focus
  call; guarded.
- **Exports not reproducible** (see "Build reproducibility").

Earlier in the milestone: oversized HUD panels; clipped tool labels and double highlight; preview
lost after right-drag pan; room art drawn outside its storey; cursor tip covering the info panel;
parallel QA runs sharing one save folder.

## Known limitations

- Windows build never launched (no Windows machine available).
- No testing on Linux Mint, real GPUs, real monitors, high-DPI displays or multi-monitor setups.
- Performance measured only with software rendering; GPU frame times unknown.
- Initial window sizing to the screen was verified only under Xvfb.
- The tooltip workaround depends on an engine defect not yet reported upstream; if a later Godot
  version fixes it, engine tooltips could be used again (not required).
- Undo/redo history is per session and is not saved (documented in `docs/SAVES.md`).
- No audio yet (planned for a later milestone).
- Licence for the game is not chosen (Shano's decision).
