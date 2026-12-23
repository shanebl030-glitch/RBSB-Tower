# Asset licensing gate

Created By Shane BlackbuRn

This gate was set by Shano on PR #3 (comments 7941013315 and 7941131827). It covers every asset in
the game: audio, art, fonts, textures, icons and dependencies. It is not legal advice. A licence
label or an automated check does not guarantee ownership, so ambiguous rights get qualified legal
review before any commercial distribution.

## Rules
1. **Allowed sources:**
   - original project-made work;
   - assets whose verified licence permits: use in the game, edits, public redistribution of the
     source file in this repository, and commercial distribution of the game.
2. **Never allowed:**
   - anything extracted or recreated from SimTower or any other proprietary game;
   - copied interfaces, art, music, branding or levels.
3. **CC0 or fully owned** is the default for this public repository.
   - CC BY needs separate approval, plus the exact required attribution and change notice.
   - Rejected outright: non-commercial, no-derivatives (where edits are needed), unlicensed, ambiguous
     or incompatible licences.
   - A game-embedding licence is **not** permission to publish the raw source file.
4. **Audio-specific rejections:**
   - recordings with intelligible private speech;
   - incidental music, radio or TV;
   - sampled copyrighted chimes;
   - anything whose rights cannot be established.
   - Use official download routes and follow each platform's terms.
5. **Two approvals before anything enters the repository or a build:** rights clearance, then
   Shano's explicit listening or visual approval of the exact file and version.
6. **No purchases** without Shano's separate, express approval. If free options fail the bar, bring
   professional alternatives with licence and cost details first.
7. **No synthetic substitutes just for convenience** (Shano rejected the synthesised samples).

## Records
- `data/asset_inventory.json` (schema 2) is the machine-readable inventory. One record per media
  file: `path`, `sha256`, `kind`, `in_game_package`, and two structured objects:
  - `provenance`: `origin` (`project-original` or `third-party`), `author`, `source`, `licence`,
    `edits`; third-party records also need `source_url`, `original_title`, `licence_id` (SPDX),
    `licence_url` and `retrieved`;
  - `approval`: `rights` and `owner_review`, each with `status` (`cleared`/`accepted`, `pending` or
    `rejected`) and, once decided, `by` and `ref` (where it was decided). A CC BY licence also
    needs `attribution_licence_approval`.
  - It also lists the engine components and the material that was rejected or is reference-only.
  - Each third-party entry must also record: source URL, original title, licence version and link,
    acquisition/verification date and any written permissions or restrictions.
- `tools/asset_inventory_check.py` (run in CI by `tools/tests/test_asset_inventory.sh`, after its
  own self-test) fails on: a tracked media file without a record, found by extension (images,
  audio, video, fonts, 3D, archives and packed resources) **or by its first bytes** when misnamed;
  paths are read NUL-separated, so spaces and other characters work; duplicate records; a listed
  file that is not tracked; a changed checksum; missing or unstructured provenance and approval;
  a licence outside the policy (NC, ND, unknown, or CC BY without separate approval).
  - `--release` also fails if anything that ships is not both rights-cleared and owner-accepted.
    Today it fails on purpose: the app icon awaits Shano's visual approval.
  - `--package DIR` compares an unpacked package with the inventory: every media file in it must
    be a listed in-game asset (matched by checksum) and every listed in-game asset must be there.
    This is the manifest-vs-package check for the release gate; it has not been run on a package yet.
  - Passing the check implies no legal guarantee.
- `THIRD_PARTY_ASSETS.md` (human-readable credits) will be created when the first third-party asset
  is approved. There are none today.

## Audit, 2026-12-22 (branch feature/0.2.0-living-tower)
| Item | Origin | Licence | Status |
|---|---|---|---|
| packaging/rbsb-tower.svg (app icon) | hand-written SVG made for this project | project-owned | listed; owner visual approval pending |
| docs/screenshots/*.png (9) | captured from the game | project-owned | listed; docs only, not packaged |
| Room, people, lift and backdrop art | drawn in code at runtime (`src/presentation`) | project-owned | no image files |
| Lift floor indicators | rectangles in code (`seven_seg.gd`) | project-owned | no font file |
| Godot Engine 4.7.2 | engine | MIT (Expat) | credited in About |
| Open Sans (Godot's bundled default font) | engine | SIL OFL 1.1 | credited in About |
| Audio | none in the repository or game | none | see the audio table below |

**Open item before any release package:** the MIT notice text and the OFL text should ship inside the
package (for example as `THIRD_PARTY_NOTICES.txt`). Today only the credit line in the About dialog
does. This will be added to `tools/package.sh` and the manifest-vs-package check at the release gate.

## Audio candidate status
| ID | Candidate | Declared licence | Downloaded / auditioned | Status |
|---|---|---|---|---|
| E1 | ThabzMalik, airport elevator (Freesound 767050) | CC0 (declared on page) | no | waiting: freesound.org is blocked in this build environment |
| E2 | tsbertalan, two-floor journey (Freesound 77789) | CC0 (declared on page) | no | as above |
| E3 | maxmaxmaxmaxmaxmaxmax, older elevator (Freesound 439420) | CC0 (declared on page) | no | as above |
| R1 | edlundart, NY diner (Freesound 515719) | CC0 (declared on page) | no | as above; mono phone recording |
| R2 | evsecrets, café (Freesound 332271) | CC0 (declared on page) | no | as above; 320 kbps MP3 source |
| R3 | Talitha5, breakfast café (Freesound 509950) | CC0 (declared on page) | no | as above |
| R4 | Ultra-Edward, café (Freesound 823831) | CC0 (declared on page) | no | as above |
| — | Shano's two downloaded clips | unknown | reference only | site and licence needed, otherwise not usable |
| — | synthesised samples v1/v2 | project-owned | — | rejected by Shano; never committed |

**Audition plan (once the site is reachable):**
1. **Download** through the official route; record the URL, author, title, licence and date, and
   the SHA-256 of the original file.
2. **Screen** each file for:
   - clipping, noise and recognisable music;
   - intelligible speech;
   - mechanical realism (a modern traction lift).
3. **Make numbered A/B clips** at matched loudness, labelled as original recording or edit/mix:
   - the full start → run → slow down → stop → doors sequence;
   - quiet, moderate and busy dining;
   - a long loop demonstration.
4. **Ask Shano to approve** exact sample IDs and versions.

Only then do integration and its own acceptance tests begin.
