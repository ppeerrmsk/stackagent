#!/bin/bash
# late.sh 名字 开关 局数 手 分钟 [存档]
S=<临时目录>; W=<临时目录>
G=/f/AGL/tmp/godot-4.8-pinned/godot.windows.opt.tools.64.exe; cd $S/lab
for ((i=0;i<$3;i+=${PER:-2})); do LAB="$2" timeout 280 "$G" --headless --path . -s tests/test_late.gd -- --save=$W/${6:-save.dat} --seeds=${PER:-2} --first=$((i+1)) --human=${4:-steady} --mins=${5:-25} > "$S/arms/$1_$i.log" 2>&1 & done; wait
