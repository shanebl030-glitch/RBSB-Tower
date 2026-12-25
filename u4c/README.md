# U4c evidence: lifts through occupied rooms (commit a18375c)

All of this is synthetic: generated towers and fixtures, never anyone's save. Rendering is
software (Xvfb with Mesa llvmpipe), so it is not a hardware performance measurement.

- `measure/`: before/after JSON for each run (`tools/measure_retrofit.gd`), the summary
  `table.md` and SHA256SUMS. Ten runs over 2 fixtures × {no retrofit, 2 shafts, 4 shafts} ×
  {before the run, live at 08:15}. Every check is clean.
- `saves-xver/`: cross-version results. The U4 build wrote saves D–G (`make_saves_u4.gd`). The
  b393040 and eaaffed .pck files, rebuilt from clean worktrees, ran `check_save.gd` on the same
  Godot 4.7.2 engine. `summary.txt` gives the matrix; `profile-journey.log` records the
  scratch-profile rollback sequence (`profile_step.gd`).
- `zoom-xvfb/`: a `zoom-compare` run (10 s per view; identical end hashes); not hardware.
- `footage/u4c-rush.mp4`: 64 s from the exported build at 30 fps, real game speeds
  (`--qa=u4-movie`), with segments listed in `u4-movie.json`. Stills are taken from the clip.
- `BUILD-SHA256.txt`: the export built at a18375c, byte-identical to the one that recorded the
  footage.

Created By Shane BlackbuRn
