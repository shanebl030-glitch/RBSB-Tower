# Milestone 0.1.0 — playable construction foundation

**Status:** Not started. Deliver a PR, not a finished release.

## Goal

> **Scope note (2026-12-19):** Shano has made Linux Mint the only target platform; the Windows items
> below are historical and no longer apply.

An original, attractive and genuinely playable 2D cutaway tower sandbox on Linux Mint, with a portable architecture for a later Windows build. Demonstrate construction, demolition, viewing and persistent saves without committing to the later simulation features.

## In scope

- Create and document a pinned stable Godot 4.x/GDScript project, using a compatible native renderer and no network services.
- Modern, original architectural art direction: visually distinct rooms with furniture, glass, materials and lighting; a calm, readable contemporary HUD; no borrowed art.
- A clear new-game experience with starting capital and a buildable plot. Ground level, multiple floors, rooms of varying widths, placement preview and explicit feedback for invalid placements.
- At least three fully functional room categories (e.g. public lobby, office, residential). Define each category's footprint, construction cost and placement constraints in data. Prevent overlapping rooms, unsupported structures, off-grid placement and negative balance.
- Demolition with explicit feedback, deterministic refund policy and no floating structures. Undo construction/demolition if feasible without compromising state integrity; otherwise document it as a future feature.
- Camera: pan, smoothly clamp zoom, reset to plot, mouse/keyboard controls, resize and fullscreen. Visible state must not accidentally build when interacting with menus.
- Preview budget, construction spending and balance. Full tenant income, people, elevators and daily economics are deliberately deferred; do not simulate or imply they already work.
- Versioned JSON or binary saves, atomic writes, validation before restoring, manual save/load, clear error feedback and preservation of the previous valid save. Document actual save path and how to back it up.
- Menus and controls should be functional; no placeholder features that appear operational.

## Acceptance criteria

- A fresh clone can open and run from documented instructions without an internet connection after engine installation.
- A new game can be constructed, demolished, zoomed and navigated. All defined invalid-placement cases are rejected without altering money or structures.
- Saving, closing, relaunching and loading restores the exact layout and balance; malformed, truncated and incompatible saves fail safely.
- No crash or unhandled error during a 30-minute scripted or manual Linux play session.
- UI works at 1024×768, 1280×1024, 1600×1200, 1920×1080 and 3840×2160, with legible text and no clipped critical controls. Record which resolutions were actually run, not just configured.
- Provide automated unit and integration tests, a headless smoke test, screenshot evidence at representative resolutions, and a reproducible performance benchmark. Define benchmark hardware and report frame-times; aim for a consistent 60 FPS at 1080p on typical hardware, not an unsupported guarantee.
- Linux native build and reproducible build instructions. Windows build/test may be delivered if available; otherwise explicitly report it as pending.
- Submit a draft PR and a factual QA report. Do not tag or release until acceptance is approved.
