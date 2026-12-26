#!/bin/bash
# Walk revision renders. Created By Shane BlackbuRn
B=/tmp/claude-0/s/683851239547/scratchpad/blender; cd $B; F=$B/wr1; rm -rf $F; mkdir -p $F
T0=$(date +%s)
for job in "after 0" "after 35" "before 0" "before 35" "crowd 20"; do
  set -- $job
  VP_SAMPLES=8 VP_RES=0.75 python3 run.py ./venv/bin/python walk_demo.py -- $F/$1_$2 $1 $2 2>&1 | grep -E "REPORT|RENDER|WALL|Error|Traceback"
done
echo TOTAL $(( $(date +%s) - T0 ))s
