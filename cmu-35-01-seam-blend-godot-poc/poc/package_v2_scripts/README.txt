RBSB CHARACTER PROOF OF CONCEPT  v2  (PRIVATE - NOT THE GAME, NOT A RELEASE)
Created By Shane BlackbuRn

WHAT THIS IS
  A small stand-alone Godot 4.7.2 test program. It draws many copies of the approved captured walk
  (CMU 35_01 stride on the MakeHuman test character, with the 0.2 s seam blend) on plain floors and
  measures how fast your computer draws them. Two methods are compared:
    sprite - the walk pre-rendered as 34 pictures, all people drawn in one GPU call (recommended)
    mesh3d - the 3D character (about 10,200 triangles) animated live for each person
  Character height on screen: 40 / 80 / 120 px = far / medium / close zoom.

SAFETY (what it does and does not touch)
  - Runs as your normal user. It refuses to run as root or with sudo.
  - Installs nothing. Does not touch RBSB-Tower, its saved towers, settings or desktop launcher.
  - Everything it writes stays inside this folder: profile/ (Godot profile, log and shader caches),
    logs/ and results/. No sound is used. No network is used.
  - The GPU choice below applies to that one run only. No system-wide setting is changed.

1. CHECK THE DOWNLOAD
     sha256sum rbsb_char_poc_v2.tar.gz
   It must match the SHA-256 posted on PR #3 and in the .sha256 file sent with it.

2. EXTRACT, THEN CHECK THE FILES
     tar xzf rbsb_char_poc_v2.tar.gz
     cd rbsb_char_poc_v2
     sha256sum -c --quiet SHA256SUMS && echo FILES OK
   Expected: FILES OK

3. SELF-TEST (about 30 s; two windows open and close by themselves)
     ./run_selftest.sh
   Expected: two lines starting "SELFTEST PASS", then one "OpenGL API ... Using Device: <your GPU>" line.

4. BENCHMARK (about 8 minutes; 21 windows open and close by themselves)
   Plug in the charger, close other heavy programs, and don't use the computer during the run.
     ./run_benchmark.sh
   Expected: 21 result lines like
     sprite  n=  250 px=  80  fps=  ...  p50=  ... ms  p95=  ... ms  draws=6
   then the GPU / driver / CPU / window / vsync lines, then "Done. Post this file: results/.../summary.txt".
   Any WARNING lines at the end matter (for example vsync forced on, or on battery). Post them too.

5. OPTIONAL: COMPARE INTEL AND NVIDIA (hybrid-graphics laptops)
   Step 4 uses the default GPU (normally Intel on a hybrid laptop). For NVIDIA in this run only:
     GPU=nvidia ./run_selftest.sh
     GPU=nvidia ./run_benchmark.sh
   This sets NVIDIA's standard PRIME render-offload variables for this program only. Check the
   "GPU:" line in the summary says NVIDIA. If it doesn't, the summary prints a WARNING: offload
   isn't available with your current driver setup. Nothing is changed and you don't need to change
   anything; just tell us. Each run has its own results folder ending in _default or _nvidia.

6. WHAT TO SEND BACK
   The summary.txt file(s). They contain GPU, driver, CPU, screen and test numbers only:
   no user names, folder paths or personal data.

STOP AT ANY TIME
   Press Ctrl+C in the terminal. The benchmark stops at once and keeps the results it already has.
   For the optional watch-it window (./run_demo.sh sprite 250 80), close the window or press Ctrl+C.

CLEAN UP / REMOVE
   ./cleanup.sh        removes profile/ and logs/ (keeps results/)
   To remove everything, delete the whole rbsb_char_poc_v2 folder (and the .tar.gz). Nothing else
   on the computer was changed, so nothing else needs undoing.

KNOWN LIMITATIONS (labelled)
   Walking only, no starts, stops or turns. People wrap round the screen edge and pass through each
   other. One character and outfit. The 3D shirt looks darker than the pre-rendered one. The test
   window is 1600x900; on a scaled (HiDPI) desktop the summary shows the actual window size.

LICENSING AND DISTRIBUTION (PRIVATE COPY ONLY)
  - Motion: CMU Graphics Lab Motion Capture Database (mocap.cs.cmu.edu), subject 35 trial 01,
    via Bruce Hahne's BVH conversion (meshula/cmu-mocap mirror). That conversion's README says:
    "CMU places no restrictions on the use of the original dataset, and I (Bruce) place no
    additional restrictions on the use of this particular BVH conversion." Credit: "The data used
    in this project was obtained from mocap.cs.cmu.edu. The database was created with funding
    from NSF EIA-0196217." CMU's own wording has been reported inconsistently, so the project
    rule is stricter: raw or stand-alone derived motion files (everything in assets/) are never
    posted publicly or shared on their own.
  - Character: MakeHuman/MPFB system assets (CC0), built in Blender.
  - Engine: Godot 4.7.2 (MIT licence; notice and third-party licences in GODOT_LICENSE.txt).
  This copy is for Shano's private testing only. Do not upload it to GitHub or elsewhere.

FILES
  rbsb_char_poc.x86_64 / .pck  program        assets/  private character and motion files
  run_selftest.sh  run_benchmark.sh  run_demo.sh  cleanup.sh  _env.sh (shared settings)
  README.txt  GODOT_LICENSE.txt  SHA256SUMS
