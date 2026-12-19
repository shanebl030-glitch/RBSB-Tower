RBSB-Tower @VERSION@ - test candidate for Windows (x86_64)
Created By Shane BlackbuRn
==========================================================

THIS IS A TEST CANDIDATE, NOT A RELEASE. It was built automatically from commit
@COMMIT@. WINDOWS HAS NOT BEEN TESTED: this build has never been run on Windows
by the developers. Treat it as experimental and please report what happens.

What is in this folder
  RBSB-Tower.exe      the game (native Windows executable, Godot @ENGINE@)
  RBSB-Tower.pck      the game data; must stay next to the executable
  CHANGELOG.md        what changed
  SHA256SUMS.txt      SHA-256 checksums of the two files above

Requirements
  64-bit Windows 10 or 11 and a GPU/driver with OpenGL 3.3 support. No internet connection,
  account or installer needed. The executable is not code-signed, so Windows SmartScreen may
  warn on first run ("More info" -> "Run anyway").

Check the download (optional)
  In PowerShell in this folder:  Get-FileHash RBSB-Tower.exe, RBSB-Tower.pck -Algorithm SHA256
  and compare with SHA256SUMS.txt.

Run
  Double-click RBSB-Tower.exe.

Install / update / roll back / uninstall
  No installer: extract anywhere. Update by extracting a newer archive into a new folder.
  Saves and settings live in %APPDATA%\RBSB-Tower\ - copy it before trying a new build if you
  want to keep your saves; restore that copy to roll back. Delete the folder to uninstall.
