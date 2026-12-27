#!/bin/bash
cd /tmp/claude-0/s/683851239547/scratchpad/blender
R() { BLENDER_USER_RESOURCES=/tmp/claude-0/s/683851239547/scratchpad/blender/mpfb_home ./venv/bin/python cmu_render.py -- "$@" 2>&1 | grep -E "DONE|Error|Trace"; }
R /tmp/claude-0/s/683851239547/scratchpad/blender/loopA.blend /tmp/claude-0/s/683851239547/scratchpad/blender/loop_vid/A profile_follow 1:545:4 0.75 16
R /tmp/claude-0/s/683851239547/scratchpad/blender/loopB.blend /tmp/claude-0/s/683851239547/scratchpad/blender/loop_vid/B profile_follow 1:545:4 0.75 16
R /tmp/claude-0/s/683851239547/scratchpad/blender/loopA.blend /tmp/claude-0/s/683851239547/scratchpad/blender/loop_vid/A feet_close 1:545:4 0.6 16
R /tmp/claude-0/s/683851239547/scratchpad/blender/loopB.blend /tmp/claude-0/s/683851239547/scratchpad/blender/loop_vid/B feet_close 1:545:4 0.6 16
CMU_FIX_DIST=9.6 R /tmp/claude-0/s/683851239547/scratchpad/blender/loopA.blend /tmp/claude-0/s/683851239547/scratchpad/blender/loop_vid/A profile_fixed 1:545:4 0.75 16
echo BATCH_DONE
