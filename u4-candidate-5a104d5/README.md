# Final U4 Linux Mint beta candidate: evidence from the package itself

Created By Shane BlackbuRn

- **Commit:** 5a104d5. **Package:**
  `RBSB-Tower-0.2.0-dev-u4-beta-candidate-5a104d5c9cac-linux-x86_64.tar.gz`, sha256
  f42d87886118dcae7f5e8e2b1b04b7fcaa51576c8590fe27b2fbe7745dda0496 (reproducible: packaged
  twice, byte-identical).
- **Inside it:** `RBSB-Tower.pck` 6add0a63…958586 and `RBSB-Tower.x86_64` d9f79ab8…a7c63.
- **How it ran:** every capture comes from that extracted package, via `./play-test-profile.sh`,
  in a throwaway home (nothing outside the package folder was written). Xvfb, Mesa llvmpipe
  (software OpenGL). **Not a GPU measurement.** The towers are synthetic; no player's save was
  used.

| Folder | What it shows |
|---|---|
| u4d/ | Moving a stair flight, driven by the real pointer: blocked shaft, inspector, red previews (offices, cut-off, flight in use), green with the fee, move (Undo lit), second move, shaft built, people on the moved flight, and a 15.6 s clip. See ../u4d/README.md for the shot list |
| u4-wip/ | Lifts through rooms: overview, offices and the close pair, flat and narrow café, compact layouts, rush with a capped queue, night 02:00, previews, inspectors |
| credits/1600x900, 2560x1600, 1024x720 | About & Credits: from the main menu, scrolled to the end, Third-party notices, and from the pause menu over a running tower (opened with real clicks; opening it changed nothing in the game) |
