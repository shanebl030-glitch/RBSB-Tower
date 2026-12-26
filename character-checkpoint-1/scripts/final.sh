#!/bin/bash
# Character checkpoint renders (final quality). Created By Shane BlackbuRn
B=/tmp/claude-0/s/683851239547/scratchpad/blender; cd $B; F=$B/cp1; rm -rf $F; mkdir -p $F
T0=$(date +%s)
VP_SAMPLES=64 VP_PXM=256 python3 run.py ./venv/bin/python turnaround.py -- $F/turn 2>&1 | grep -E "WALL|STATS|Error"
VP_SAMPLES=64 ./venv/bin/python portrait.py -- $F/turn 2>&1 | grep -E "Error"
for spec in "chen walk,idle,sit_eat,sit_type -90" "chen walk,sit_eat,sit_type -35" "ava walk -90" "dora walk -35" "ben walk,sit_type -35"; do
  set -- $spec
  VP_SAMPLES=48 VP_PXM=256 python3 run.py ./venv/bin/python poses.py -- $F/$1_$3 $1 $2 $3 all 2>&1 | grep -E "WALL|STATS|Error"
done
echo TOTAL $(( $(date +%s) - T0 ))s
