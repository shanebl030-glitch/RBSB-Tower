# CMU 35_01 retargeted onto the MakeHuman test character: isolated demonstration (D-E1)

Status: **for Shano's and James's visual review. Not integrated, not approved, not a release.**
Scope as approved in D-E1: one existing capture (CMU trial 35_01, a straight walk), one character (MPFB/MakeHuman
`office_worker_m1` with the accepted D-B4 hands). No start, stop or turn was made up. No further motion or assets were
downloaded. Nothing in the game changed. This folder holds renders, summary measurements and my scripts only. It holds
**no BVH and no per-frame motion or joint data**: the capture and the baked files stay private in the session.

## Videos (all real time: 30 fps = every 4th frame of the 120 fps capture)
| File | What it shows |
|---|---|
| `videos/01_profile_follow.mp4` | Profile; the camera follows at a constant speed (it never bobs, so pelvis rhythm stays visible). The full 2.98 s capture plays twice. |
| `videos/02_tq_follow.mp4` | Three-quarter view, following camera. |
| `videos/03_profile_fixed.mp4` | Profile, **fixed world camera**: the whole 3.93 m walk on a world-fixed floor (0.5 m checker plus white lines every 0.5 m), to show any drift. |
| `videos/04_tq_fixed.mp4` | Three-quarter view, fixed world camera. |
| `videos/05_front_close.mp4` | Front close-up: shoulders, arms, hands, shirt and jeans. |
| `videos/06_raw_vs_corrected_profile.mp4` | Raw transfer and corrected version side by side, the same frames; real time, then half speed. |
| `videos/07_raw_vs_corrected_feet.mp4` | Feet close-up of raw vs corrected (shoe contact); real time, then half speed. |
| `videos/08_stride_loop_seam.mp4` | One stride (source frames 121–256) repeated 4 times **with no blending**. A red frame marks each wrap so the seam can be judged. |
| `videos/09_game_scale.mp4` | The corrected walk at about 40, 80 and 120 px character height, each at 1:1 and at 2× pixels. |

Images: `images/measurements_raw_vs_corrected.png` (per-frame plots), `images/hands_raw_vs_corrected.png`,
`images/contact_sheet_stride.png`, `images/game_scale_still.png`.

## What was done (each correction is tied to a measured problem in the raw transfer)
**Raw transfer:** each mapped source joint's world rotation, measured from Bruce Hahne's frame-0 T-pose, is applied to
the matching MPFB bone, with MPFB posed in a matching T-pose. The relaxed D-B4 finger pose follows the captured wrist;
fingers were not captured. Pelvis travel is scaled by the leg-length ratio 1.024 (MPFB 0.887 m / source 0.866 m). One
height calibration is applied (a flat mid-stance shoe on the floor). Timing is untouched: 358 frames at 120 fps,
mean 1.33 m/s, 3.93 m travel, stride 1.49 m. Raw upper-arm and forearm directions match the source exactly (0.0° on
every frame).

| Problem measured in the raw transfer | Correction | Result after correction |
|---|---|---|
| Capture jitter, plus glitches near source frames 12 and 97: frame-to-frame pelvis speed swings 0.24–2.63 m/s; every joint spikes to about 21 m/s² at frame 97 in the 30 fps video | Zero-phase Gaussian low-pass on the source (σ = 2.5 frames at 120 fps, about 6 Hz) | Pelvis speed 1.14–1.64 m/s (the natural in-stride variation). Upper body ≤ 7.4 m/s² at 30 fps |
| The source's legs differ by about 15 mm (R longer); MPFB's legs are equal, so the **right shoe never touched the floor** (lowest 19.5 mm) and left stances hovered 10–13 mm | Two-bone leg IK: each ankle follows the source's own scaled ankle path, the knee stays in its captured plane and the foot keeps its captured orientation. Soft limit near full extension; pelvis 6 mm lower | Both shoes plant |
| Remaining stance gap of 3.6–11.4 mm per stance | Vertical-only contact pass: one constant gap per stance, ramped in and out over 14 frames, never below the floor. **Horizontal motion left as captured** | Median stance gap −0.5 to +3.2 mm. Deepest −0.5 mm. No frame below −2 mm |
| **Fingers inside the jeans** in 146 (L) and 132 (R) of 358 frames, down to −41.4 / −22.4 mm. The captured subject is narrower than this character, so captured arm paths pass through his thighs | Body-width compensation: the whole arm sits 5° further out from the body (same on both sides) | 0 frames inside. Minimum finger clearance +15.0 mm (L) and +36.9 mm (R) |

## Measurements (shoe mesh, every 120 fps frame; `reports/*.json`)
| | Raw | Corrected |
|---|---|---|
| Lowest sole point L / R (mm) | 3.1 / 19.5 | −0.5 / 1.0 |
| Stance gap medians L / R (mm) | 9.9–12.9 / no stance reached | −0.5–3.2 / 1.2–1.3 |
| Max slide of the contact patch per 120 fps frame L / R (mm) | 2.01 / n.a. | 0.96 / 1.08 |
| Sustained drift per stance (mm) | 3.8–5.7 (L) | 2.7–7.2 (L), 4.5–5.2 (R) |
| Min sole clearance in swing L / R (mm) | 6.0 / 22.4 | 6.3 / 6.7 |
| Joint acceleration at 30 fps, max: feet / knees / upper body (m/s²) | 57 / 48 / 23 | 38 / 21 / 7.4 |
| Finger-to-clothes min L / R (mm); frames inside | −41.4 / −22.4; 146 / 132 | +15.0 / +36.9; 0 / 0 |

Foot accelerations of 35–38 m/s² occur at heel strike and toe-off and match the source's own ankle (44–55 m/s² unfiltered).

## Loop seam (not blended, deliberately)
The best phase match inside the capture is source frames 121 → 257 (one stride, 1.13 s, 1.49 m of travel). At the wrap,
pelvis-relative joints jump by up to 22 mm (right wrist), 21 mm (left knee, sideways) and 19 mm (head). Velocity jumps
by 0.22 m/s and pelvis height by −3.7 mm. A typical joint moves about 49 mm between 30 fps video frames, so the jump is
within one frame's motion but in the wrong direction. I expect a **small visible hitch**: please judge in video 08. A
seamless loop would need a short blend across the seam, and I have not done that.

## Honest limits and open points
- **Arms sit forward of the source.** Raw arm *angles* match the source, but MPFB's shoulders sit about 5 cm further
  forward of the pelvis than the converter's shoulders (Hahne's layout: zero-length thorax, shoulders on Spine1). So
  the hands swing about 9 cm further forward in absolute terms. The 5° width compensation adds up to 2.4° of forward
  pitch. The swing range is unchanged (about 25°). Not corrected: James asked for the arms not to be altered beyond
  evidence.
- The low-pass softens the capture slightly. The contact pass changes leg rotations by a few degrees. Toes are rigid
  with the shoe; fingers are a fixed relaxed pose.
- Swing sole clearance falls to 6–7 mm at its lowest. There is no scuff, but it is close.
- Drift while planted is 3–7 mm per stance, because I did not lock it horizontally (James: correct only what is evidenced).
- The game-scale sizes are approximate (the frame is scaled so the figure fills about 95% of the stated height).
- Bug found and fixed while preparing this: a code restructure had silently turned leg IK on for the "raw" reference.
  The raw files were rebuilt with IK truly off, and the corrected bake was re-run and is identical (0.0 mm difference).
- Evidence is renders only. Not tested in Godot or at game frame rates. No runtime integration.

Source: CMU Graphics Lab Motion Capture Database, trial 35_01, via Bruce Hahne's BVH conversion (community mirror
meshula/cmu-mocap, file SHA-256 91d947f8…bc066). Licence notes are in `../cmu-35-01-raw-preview/PROVENANCE-AND-LICENCE.md`.
Character: MPFB2 (GPLv3 code) with CC0 MakeHuman assets.

Created By Shane BlackbuRn
