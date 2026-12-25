# U4d evidence: moving a stair flight, and the final U4 candidate's stills

Created By Shane BlackbuRn

- **Game files:** exported from a22d2a0. `RBSB-Tower.pck` b5f94ccf…98ddc and
  `RBSB-Tower.x86_64` d9f79ab8…a7c63. These are byte-identical to the c5e95d0 candidate package;
  that commit changed only the save-protection scripts.
- **How it ran:** the packaged game, through `./play-test-profile.sh` in a throwaway home
  (nothing outside the package folder was written). Xvfb at 1600×900, Mesa llvmpipe (software
  OpenGL). **This is not a GPU measurement.** The tower is synthetic, never a player's save.
- **Input:** real pointer events (hover, clicks on the tower, the inspector button and tools).
  The clip is 30 fps `--write-movie`; its last ten seconds run at 1×.

| File | What it shows |
|---|---|
| u4d-1-shaft-blocked-by-two-flights.png | A shaft wanted at bays 36–38 (G–4) is refused: two staggered flights are in the way |
| u4d-2-flight-inspector.png | Flight inspector: "On these stairs or crossing them", **Move this flight ($4,000)** |
| u4d-3-preview-red-offices-in-the-way.png | Red: the offices in the way are named and outlined |
| u4d-4-preview-red-would-cut-off.png | Red: bays 1–2 would cut off the four floor-2 offices (named, outlined) |
| u4d-5-preview-red-flight-in-use.png | Red: the place is fine, but 1 person is on or crossing the flight (a click there moved nothing and charged nothing) |
| u4d-6-preview-green-fee.png | Green: −$4,000, balance after, "Everyone who can reach a room now still can" |
| u4d-7-flight-moved.png | Moved; charged $4,000 once; Undo lit. The faint stairs at the old place are the game's 0.55 s removal effect, caught mid-fade |
| u4d-8-shaft-built-in-the-freed-column.png | Second flight moved (bays 48–49); the shaft is built at 36–38, G–4 |
| u4d-9-people-use-the-moved-flight.png | People using the moved flight; 1,800 ticks with `verify()` every tick: no problems, nobody lost (84/84), 0 abandoned |
| u4d-move.mp4 | The whole sequence (15.6 s) |
| u4d-move.json, qa-u4d-move-result.json | Every check, the preview tips, and the renderer and system of the run |
| u4-wip-final/ | The U4 stills scenario re-run from the same package (lifts through rooms, capped queues, night, previews, inspectors) |
