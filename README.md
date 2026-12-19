# RBSB-Tower

**A quality-first, original high-definition 2D skyscraper management game.**

RBSB-Tower is an independent game about design, construction, finance, residents, businesses and vertical transportation. The goal is a native, offline desktop game for **Linux Mint** (x86-64), with an accessible interface, smooth camera controls and reliable saved games. Linux Mint is the only target platform (owner decision, 2026-12-19); Windows is not supported or planned.

## Development status

**Pre-alpha — v0.1.0 construction foundation in review** (branch `feature/0.1.0-foundation`).
Playable from source: build lobbies, cafés, offices and apartments, demolish, undo/redo, pan/zoom, and
save/load. Tenants, income, people and elevators are not implemented yet. No release has been published.

## Quick start (from source)

1. Install [Godot 4.7.2-stable](https://godotengine.org/download/archive/4.7.2-stable/) (standard build).
2. `godot --path /path/to/RBSB-Tower` — or open `project.godot` in the editor and press F5.

Tests: `tools/run_tests.sh` and `tools/smoke_headless.sh`. Builds: `tools/build.sh`; test-candidate archives: `tools/package.sh`. Full details:
[docs/BUILDING.md](docs/BUILDING.md) · saves: [docs/SAVES.md](docs/SAVES.md) ·
design: [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) · provenance: [docs/ASSETS.md](docs/ASSETS.md) ·
QA: [docs/QA-REPORT-0.1.0.md](docs/QA-REPORT-0.1.0.md) · genre: [docs/GENRE-RESEARCH.md](docs/GENRE-RESEARCH.md) ·
[CHANGELOG.md](CHANGELOG.md).

## Team

- **Shano (RBSB):** Project owner, creative direction, acceptance testing and release approval.
- **Claude:** Lead developer; implementation, automated tests, build packaging and development reports.
- **ChatGPT:** Requirements, architecture review, independent quality assurance, test planning, code review and release readiness.

GitHub is the source of truth. Work on a feature branch, open a pull request, attach evidence and wait for Shano to approve merging or releasing. Start with [the first development brief](docs/MILESTONE-0.1.0.md), [quality gates](docs/QUALITY.md), and [development workflow](CLAUDE.md).

## Direction

Modern architectural cutaway graphics, an original visual identity and original or properly licensed code and artwork. The project will not copy any existing game's source code, art, audio, maps, interface or other proprietary content.

## Roadmap

See [docs/ROADMAP.md](docs/ROADMAP.md). Each milestone is gated by quality, not a release date.

## License

A distribution license has not yet been selected; Shano will decide before the first public game release. Do not add a license or third-party assets without documenting and obtaining approval for them.

---

Created By Shane BlackbuRn
