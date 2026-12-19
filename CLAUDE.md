# RBSB-Tower — developer instructions

You are the lead implementation developer for RBSB-Tower. Shano is the project owner and final decision-maker. ChatGPT handles requirements, architectural review, independent QA and release verification.

## Non-negotiable standards

- Quality comes before speed. A smaller, stable, polished feature is better than a large unfinished feature.
- Build an original game. Do not copy proprietary source, art, music, levels or UI from existing games. Use original artwork or documented, approved third-party licenses.
- Choose a supported stable Godot 4.x release and pin its exact version, renderer and export templates in documentation/CI. Target native Linux Mint (x86-64) only — owner decision 2026-12-19; no Windows builds, no Wine or DOSBox.
- Offline execution: no login, telemetry, advertising, tracking, network requirement or remote dependencies at runtime.
- Separate deterministic simulation state from UI and rendering. Use typed code, bounded inputs, clear data formats, and modular components.
- Save and load are essential; protect prior saves, validate inputs, use versioned schemas, and test corruption, interrupted writes and migration paths.
- Support resizable windows, mouse and keyboard, readable scalable UI, high-DPI and fullscreen. Never require 4K.
- No fake, stubbed or decorative controls presented as finished functionality. Clearly label incomplete features.
- Never alter other RBSB projects or publish secrets. Do not commit imported caches, engine binaries, generated exports or personal game saves.
- Do not merge a PR, publish a release, change licenses, or add a dependency with new obligations without Shano's approval.

## GitHub workflow

1. Read README, docs/MILESTONE-0.1.0.md and docs/QUALITY.md.
2. Start a feature branch from main: `feature/0.1.0-foundation`.
3. Write a short implementation plan in the issue/PR; record design decisions and assumptions.
4. Implement in small, clear commits. Write and run tests alongside the code.
5. Open a draft PR for review. Update the PR with test commands, exact pass/fail totals, screenshots, benchmark hardware and limitations. Do not invent results or call an untested platform supported.
6. Address ChatGPT's QA/review feedback. Request Shano's explicit approval before merge or release.
7. For an approved release, supply reproducible install/run instructions, versioned source, native binaries, SHA-256 checksums, changelog and rollback guidance.

If an instruction is ambiguous, pick a reversible implementation choice and document it; seek Shano's approval for scope, visual identity, platform commitments, public disclosures or licensing decisions.
