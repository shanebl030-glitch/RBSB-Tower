# Quality and release gates

Quality is the release gate, not a deadline. All evidence belongs to the exact commit/build under review.

| Gate | Required evidence |
|---|---|
| Architecture | Separated simulation, presentation and persistence; documented data boundaries and dependencies. |
| Functional | Each milestone acceptance criterion demonstrated; no working control misrepresents its behaviour. |
| Automated | Unit, integration and smoke tests run from reproducible commands; report totals, failures and skipped tests. |
| Regression | Previous confirmed features pass again; fixes have regression tests. |
| Persistence | Save/load round trip, corrupt and incompatible input rejection, failure safety, prior-save protection, migration tests when schema changes. |
| UI | Resolution/resize checks, readable labels, keyboard/mouse navigation, clear error messages, no unintended clipped controls. |
| Performance | Repeatable scenario with hardware, renderer, resolution, FPS/frame-time and memory measurements. No universal performance claim from one machine. |
| Reliability | Repeated clean launches, exit/restart, long-running test, error log inspection and no known critical data-loss/crash issue. |
| Security/privacy | Offline default, no secrets or personal data in repository; explicit dependency and asset provenance. |
| Asset licensing | Every media file in `data/asset_inventory.json` with SHA-256, source, author, licence and edits (CI-checked). Rights clearance **and** Shano's explicit listening/visual approval of the exact file before it enters the repository or a build. Licence notices shipped in packages; manifest-vs-package check at release. See `docs/ASSET-LICENSING.md`. |
| Audio (once approved) | Event-driven lift audio that follows real door and motion states (start/run/stop clips crossfaded, silent when idle). Crowd level follows actual occupancy and opening hours. Spatial/zoom attenuation, bounded voice budget, master/SFX/ambience sliders and mute. Tests at empty/light/busy, rush hour, pause, speed change, load mid-ride, demolition and zoom, plus a sustained listening test. Real Linux Mint listening test and owner acceptance. |
| Packaging | Native build tested on declared OS, versioned artifacts, SHA-256, install/run/uninstall and rollback instructions. |
| Review | Independent QA and code review completed; known limitations recorded; Shano approves merge and release. |

## Severity and decision

- **Critical:** crash on normal actions, save loss/corruption, security/privacy exposure. Release blocked.
- **High:** core milestone feature broken, inaccessible critical UI, repeatable severe performance degradation. Release blocked unless scope is revised and re-approved.
- **Medium/low:** documented limitations may be accepted by the project owner if they do not undermine the milestone.

For each release include a checklist with PASS / FAIL / NOT RUN / NOT APPLICABLE, test commands, exact measurements and evidence. A test not run is not a pass. Record OS, engine version, machine or runner and commit SHA.

## Conventional testing

CI should run deterministic tests and a headless launch on PRs. Pin engine/toolchain versions, avoid relying on downloads during runtime, and preserve logs when tests fail. GUI, installation, performance and device-specific testing require real evidence in addition to CI.
