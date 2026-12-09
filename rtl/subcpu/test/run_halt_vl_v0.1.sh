#!/bin/sh
# run_halt_vl_v0.1.sh 版0.1: CWAI/SYNC 待ち中の HALT 応答の試験
R=/export/nas/archives/FM-11/one_borad_FM-11/rtl; W=/tmp/claude-1000/s/850502319243/scratchpad/halt1
cd $R/subcpu
verilator --cc --exe --build -j 4 -O1 -Wno-fatal -Wno-lint -Wno-style --top-module mc6809u -I$R/subcpu -Mdir $W ${DUT:-$R/subcpu/mc6809u_v0.5.v} $R/subcpu/test/tb_halt_v0.1.cpp >$W.log 2>&1 || { tail -20 $W.log; exit 1; }
$W/Vmc6809u; rc=$?; rm -rf $W $W.log; exit $rc
