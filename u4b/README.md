# U4b WIP stills (genuine, exported build)

Commit: 4d4c051 (feature/0.2.0-living-tower). Godot 4.7.2 export, run under xvfb at 1600x900
with Mesa llvmpipe (software renderer: not a GPU measurement).

Command:
`xvfb-run -a -s "-screen 0 1600x900x24" build/linux/RBSB-Tower.x86_64 --resolution 1600x900 -- --qa=u4-wip --qa-out=DIR`

Result: `qa-u4-wip-result.json` (passed). Checks and texts: `u4-wip.json`. Build hashes:
`BUILD-SHA256.txt`. The tower is synthetic (built by the scenario), not anyone's save.

Created By Shane BlackbuRn
