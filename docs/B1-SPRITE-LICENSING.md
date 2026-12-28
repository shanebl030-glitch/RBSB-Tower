# B1 sprite people: licence and attribution verification

Created By Shane BlackbuRn

This record answers decision 8131443412 on PR #3, which approved the generic MakeHuman sprites for the
**private beta package**, "subject to documented verification of all applicable MakeHuman and CMU
motion-derived asset licensing and attribution requirements".

It is not legal advice. It records what each source's own licence text says, where it was read, and
what follows for RBSB-Tower. Anything uncertain is listed as such at the end. The asset licensing
gate (`docs/ASSET-LICENSING.md`) still applies in full.

## Scope

**Covered:**
- the B1 atlases `walk_48.png`, `walk_96.png`, `walk_192.png` and `walk_288.png`, plus
  `people_atlas.json`;
- the one generic test character they show;
- one walk cycle.

**Not covered:**
- the private reference photographs. They stay private under the G5 gate and are in no atlas.
- the founder's own sprite set (FS1, below): same sources, but private under G5 for a different
  reason (his likeness).
- any public distribution. The atlases stay git-ignored (`/private_assets/`) and outside every
  export (`export_presets.cfg` excludes `private_assets/*`, and a unit test checks this). A private
  package ships them in a separate `people_atlas/` folder next to the executable.

## 1. Character: MakeHuman / MPFB assets

### 1.1 Tool and source

| Item | Value |
|---|---|
| Tool | MPFB 2.0.18 (Blender extension), source checkout `makehumancommunity/mpfb2` at commit `30c159e4632ce72a6c0c6ec9650987cf432608cc` |
| Asset pack | MakeHuman system assets, `hm08-mh_system_CC0.zip` |

### 1.2 What the licence texts say

- **MPFB's `LICENSE.md`, section C:** the assets are "any data contributing to the output from
  MPFB": base mesh, proxies, targets, modifiers, textures, clothes, rigs, poses, expressions and mesh
  JSON. "These assets have been released under CC0 1.0 Universal". The full text is in
  `LICENSE.ASSETS.md`.
- **MPFB's `LICENSE.md`, section D, on output:** "the MakeHuman team makes no claim whatsoever over
  output such as … Renderings … Graphical data generated via scripting or plugins". It adds: "As the
  assets have been released under CC0, there is no limitation on what you can do with this combined
  output."
- **MPFB's code** is GPLv3. It is a build-time tool only: no MPFB code is in the game or its
  packages. The atlases are renderings, which section D says carry no code.
- **Each asset's own file header** (for example `male_casualsuit03.mhclo`): "This asset was
  explicitly released as CC0 in september 2020", naming the copyright holders at the time of release
  (Data Collection AB, Joel Palmius, Jonas Hauquier).

### 1.3 Assets used by the B1 character (`b1_loop.blend`)

| Asset | Kind | Licence |
|---|---|---|
| base mesh + targets | body | CC0 |
| `middleage_caucasian_male` | skin | CC0 |
| `male_casualsuit03` | clothes | CC0 |
| `shoes01` | shoes | CC0 |
| `short02` | hair | CC0 |
| `high-poly` + brown eye material | eyes | CC0 |
| `eyebrow001`, `eyelashes01` | face | CC0 |
| `teeth_base`, `tongue01` | mouth | CC0 |
| default rig | skeleton | CC0 |

The SHA-256 checksums of these asset files inside the pack are in the private working notes.

### 1.4 Conclusion

- No restriction applies to use, editing, inclusion in a sold game or redistribution of the renders.
- No attribution is required. A courtesy credit is planned (section 4).

## 2. Motion: CMU Graphics Lab Motion Capture Database, subject 35, trial 01

### 2.1 Data used

| Item | Value |
|---|---|
| Clip | One walk, `35_01` |
| Conversion | Bruce Hahne's BVH conversion |
| Retrieved from | GitHub copy `meshula/cmu-mocap` at commit `09a07f54f3bbb58797325f009282d0b2048a2871`, path `data/035/35_01.bvh` |
| SHA-256 | `91d947f840845d00054dd331cb7e5c6a0195ee56406dc43273dbdc26467bc066` |
| Approval | Shano approved this single-file pilot on PR #3 (D-E1), after the official CMU site could not be reached from the build environment. |

### 2.2 What the terms say

These are quoted in that copy's `READMEFIRST.txt`, which was read before download:
- **Conversion author:** "CMU places no restrictions on the use of the original dataset, and I
  (Bruce) place no additional restrictions on the use of this particular BVH conversion."
- **CMU's wording, as quoted there:** "free for use in research and commercial projects
  worldwide".
- **Requested acknowledgement:** "The data used in this project was obtained from
  mocap.cs.cmu.edu. The database was created with funding from NSF EIA-0196217."
- CMU's FAQ is widely reported to add that the data may be included in commercially sold products,
  but **may not be resold directly, even in converted form**. RBSB-Tower follows that stricter
  reading. The BVH, the retargeted animation and any standalone motion file are never published or
  sold. Only rendered sprite images inside the game package are distributed.

### 2.3 Processing

- Retargeted to the MPFB rig with a rigid-leg fix and a 0.2 s seam blend (the approved B1 re-bake).
- Rendered as 34 frames per tier.
- An atlas holds pictures of one walk cycle, not joint data. Even so, the atlases are treated as
  derived motion and kept private until the public-use decision.

### 2.4 Conclusion

- Inclusion in the private beta package is permitted.
- The acknowledgement above must appear in the credits.
- The motion must never be redistributed as data.

## 3. Engine and tools

- **Blender:** GPL. Renders made with it belong to the user.
- **Pillow** (atlas packing): HPND. Build-time only.
- **Godot:** MIT, already credited in the game's notices.

None of these adds obligations to the atlases.

## 4. Attribution to ship with the private beta package

The package's `people_atlas/CREDITS.txt`, and the About/notices text while MakeHuman people are
installed, must include:

> People sprites rendered from MakeHuman assets (CC0 1.0, makehumancommunity.org) with MPFB.
> Walk motion: CMU Graphics Lab Motion Capture Database, subject 35 trial 01 (BVH conversion by
> Bruce Hahne). The data used in this project was obtained from mocap.cs.cmu.edu. The database was
> created with funding from NSF EIA-0196217.
> Created By Shane BlackbuRn

## 5. Open points (honest list)

- The official CMU pages (`mocap.cs.cmu.edu`) could not be opened from the build environment on
  27 December 2026 (connection reset). The CMU wording above is therefore taken from the conversion's
  README and secondary sources, not read first-hand today.
  - **Action:** Shano, or anyone with access, saves `https://mocap.cs.cmu.edu/faqs.php` as PDF.
  - Attach it to this record before any **public** release. It is not needed for the private beta.
- `meshula/cmu-mocap` is a personal GitHub copy, not an institutional mirror. The checksum above
  identifies the exact file used.
- `data/asset_inventory.json` records tracked files only. The atlases are not tracked, so their
  checksums are recorded in the private package's SHA256SUMS instead. Public distribution would need
  inventory records and Shano's separate authorisation.

## FS1: the founder's private sprite set (decision 8135797501)

Shano approved a dedicated sprite set for the single founder, rendered from his frozen, approved
model.
- **Files:** `private_assets/founder/` (git-ignored). The private package ships it in a separate
  `founder_atlas/` folder next to the executable, apart from `people_atlas/`. It is never in an
  export or on public GitHub.
- **Sources:** the same as the generic set. The MakeHuman/MPFB body and clothing assets are CC0
  (section 1). The walk is the same approved CMU subject 35 trial 01 cycle and pipeline (section 2),
  so the same attribution applies. The likeness itself is Shano's: it is private by his decision
  (G5), not because of a third-party licence.
- **Use:** only the one founder. Its `people_atlas.json` is marked `"subject": "founder"`. The
  ordinary-people loader refuses such a set, and the founder loader refuses an unmarked set
  (`test_fs1_founder_atlas`).
- **Fallback:** without the set, the founder is drawn as his plain Classic figure, never as the
  generic sprite (`test_founder_sprites`). The set changes nothing in the simulation or saves.
- **Height:** the model's top is at 1.996 m against his recorded 1.80 m. The approved model is
  unchanged; the game draws him at 1.80 m. The stride scales with the drawn height, so feet stay
  planted.

