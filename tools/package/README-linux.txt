RBSB-Tower @VERSION@ - test candidate for Linux (x86_64)
Created By Shane BlackbuRn
==========================================================

THIS IS A TEST CANDIDATE, NOT A RELEASE. It was built automatically from commit
@COMMIT@ for owner acceptance testing. It has not been approved for release.
Read TEST-NOTES.txt first: what this build is for, how to keep your saves safe, a checklist and
the known limitations.

What is in this folder
  RBSB-Tower.x86_64   the game (native Linux executable, Godot @ENGINE@)
  RBSB-Tower.pck      the game data; must stay next to the executable
  play-test-profile.sh   start the game with separate test saves/settings (see TEST-NOTES.txt)
  find-my-saves.sh       list every place holding RBSB-Tower saves (day, balance) and what your
                         shortcuts open; reads only (see TEST-NOTES.txt)
  backup-my-saves.sh     make a verified private backup of your saves first (--from <folder>)
  copy-saves-to-test-profile.sh   copy (never move) your saves into ./test-profile to try them
  save-locations.sh      shared by the three scripts above (not run on its own)
  TEST-NOTES.txt      what to test, known limitations, packaged assets
  THIRD-PARTY-NOTICES.txt   engine and font licences (Godot MIT, Open Sans OFL 1.1, ...)
  PCK-CONTENTS.txt    every file inside RBSB-Tower.pck, as listed by the engine
  bench-this-pc.sh    optional hardware benchmark for this computer (see below)
  install-desktop-entry.sh   optional: add the game to your application menu (see below)
  rbsb-tower.svg      the game's icon (used by the menu entry)
  CHANGELOG.md        what changed
  SHA256SUMS.txt      checksums of the files above

Requirements
  64-bit Linux (developed for Linux Mint 22 / Ubuntu 24.04 class systems), a desktop session,
  and a GPU/driver with OpenGL 3.3 support. No internet connection, account or installer needed.

Check the download (optional but recommended)
  cd RBSB-Tower-@VERSION@-@CANDIDATE@-@COMMIT@-linux-x86_64
  sha256sum -c SHA256SUMS.txt          (every line must say OK)

Run
  Double-click RBSB-Tower.x86_64, or from a terminal in this folder:
    ./RBSB-Tower.x86_64
  If it will not start, make it executable first:  chmod +x RBSB-Tower.x86_64
  Useful options:  ./RBSB-Tower.x86_64 --fullscreen      ./RBSB-Tower.x86_64 --resolution 1600x900

Install / update
  There is no installer. Extract the archive anywhere (for example ~/Games). To update, extract
  the newer archive into a new folder; saves are kept separately (see below) and are not touched.

Application menu entry (optional)
  ./install-desktop-entry.sh             adds RBSB-Tower to Menu > Games, for your account only
  ./install-desktop-entry.sh --remove    removes it again (the game and saves stay)
  No sudo needed. It writes ~/.local/share/applications/rbsb-tower.desktop and the icon. If you
  update to a new folder, run it again from the new folder so the menu starts the new build.

Saves and settings
  ~/.local/share/RBSB-Tower/   (saves/ holds slot_N.rbsbsave and its .bak backup)
  ./play-test-profile.sh uses ./test-profile/RBSB-Tower/ in this folder instead, so a build you
  play that way keeps its tower there, not in ~/.local/share.
  Before trying a new build: ./find-my-saves.sh, then ./backup-my-saves.sh --from <the folder
  with your current tower> (a verified copy in ~/RBSB-Tower-backups). See TEST-NOTES.txt.

Roll back
  Delete the new folder and run the previous one. If a newer build changed a save you want to
  keep using in an older build, restore the backup you made first (its MANIFEST says where).

Uninstall
  If you added the menu entry, run ./install-desktop-entry.sh --remove first. Then delete this
  folder. To also remove saves and settings: delete ~/.local/share/RBSB-Tower/

System report (for testing and bug reports)
  In the game: Menu > About & Credits > System report (Copy to clipboard or Save to file). From a terminal:
    ./RBSB-Tower.x86_64 -- --system-report
  It lists the renderer, GPU and driver the game is using, OS, CPU, memory and display. It contains
  no user name or file paths and nothing is ever sent anywhere.

Hardware benchmark (optional)
  ./bench-this-pc.sh          (or ./bench-this-pc.sh --quick)
  Runs the built-in benchmark fullscreen three ways (no cap, vsync, 60 fps cap) on the default
  GPU and, if an NVIDIA driver is present, again with NVIDIA render offload for those runs only.
  It needs no sudo and changes no drivers, display settings or saves. Results go to
  ~/rbsb-bench-<date>/REPORT.txt and include the GPU the game actually used.
  On laptops, plug in the charger first. Full instructions: docs/HARDWARE-TESTING.md in the
  source repository.

What has and has not been tested
  Tested: automated suites, and this exact build running under Xvfb with Mesa llvmpipe
  (software OpenGL) on Ubuntu 24.04 in CI / a cloud container.
  NOT RUN by the developers: real Linux Mint desktop, real GPU hardware, high-DPI screens.
  Please report what you see (GPU and driver, resolution, smoothness, any ERROR lines).

Report problems on the GitHub pull request, with the console output if the game shows errors.
