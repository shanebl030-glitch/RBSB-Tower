#!/bin/bash
# Matched-camera re-renders. Created By Shane BlackbuRn
B=/tmp/claude-0/s/683851239547/scratchpad/blender; cd $B; F=$B/wr1
while pgrep -f final4.sh >/dev/null; do sleep 5; done
for job in "before 0 -0.7779,8.3967" "before 35 -0.7779,7.3014" "after 35 -0.7779,7.3014"; do
  set -- $job; rm -rf $F/$1_$2
  VP_CAM=$3 VP_SAMPLES=8 VP_RES=0.75 python3 run.py ./venv/bin/python walk_demo.py -- $F/$1_$2 $1 $2 2>&1 | grep -E "RENDER|WALL|Error|Traceback"
done
echo DONE5
