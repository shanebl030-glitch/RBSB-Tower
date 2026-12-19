RBSB-Tower @VERSION@ - test candidate for Linux (x86_64)
Created By Shane BlackbuRn
==========================================================

THIS IS A TEST CANDIDATE, NOT A RELEASE. It was built automatically from commit
@COMMIT@ for owner acceptance testing. It has not been approved for release.

What is in this folder
  RBSB-Tower.x86_64   the game (native Linux executable, Godot @ENGINE@)
  RBSB-Tower.pck      the game data; must stay next to the executable
  CHANGELOG.md        what changed
  SHA256SUMS.txt      checksums of the two files above

Requirements
  64-bit Linux (developed for Linux Mint 22 / Ubuntu 24.04 class systems), a desktop session,
  and a GPU/driver with OpenGL 3.3 support. No internet connection, account or installer needed.

Check the download (optional but recommended)
  cd RBSB-Tower-@VERSION@-candidate-@COMMIT@-linux-x86_64
  sha256sum -c SHA256SUMS.txt          (both lines must say OK)

Run
  Double-click RBSB-Tower.x86_64, or from a terminal in this folder:
    ./RBSB-Tower.x86_64
  If it will not start, make it executable first:  chmod +x RBSB-Tower.x86_64
  Useful options:  ./RBSB-Tower.x86_64 --fullscreen      ./RBSB-Tower.x86_64 --resolution 1600x900

Install / update
  There is no installer. Extract the archive anywhere (for example ~/Games). To update, extract
  the newer archive into a new folder; saves are kept separately (see below) and are not touched.

Saves and settings
  ~/.local/share/RBSB-Tower/   (saves/ holds slot_N.rbsbsave and its .bak backup)
  Before trying a new build, copy that folder somewhere safe if you want to keep your saves.

Roll back
  Delete the new folder and run the previous one. If a newer build changed a save you want to
  keep using in an older build, restore the copy of ~/.local/share/RBSB-Tower/ you made first.

Uninstall
  Delete this folder. To also remove saves and settings: delete ~/.local/share/RBSB-Tower/

What has and has not been tested
  Tested: automated suites, and this exact build running under Xvfb with Mesa llvmpipe
  (software OpenGL) on Ubuntu 24.04 in CI / a cloud container.
  NOT RUN by the developers: real Linux Mint desktop, real GPU hardware, high-DPI screens.
  Please report what you see (GPU and driver, resolution, smoothness, any ERROR lines).

Report problems on the GitHub pull request, with the console output if the game shows errors.
