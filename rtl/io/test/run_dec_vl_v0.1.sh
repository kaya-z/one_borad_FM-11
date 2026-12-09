#!/bin/sh
# run_dec_vl_v0.1.sh 版0.1 kbd_decode 単体試験
R=/export/nas/archives/FM-11/one_borad_FM-11/rtl; W=/tmp/claude-1000/s/850502319243/scratchpad/dec1
verilator --cc --exe --build -j 4 -O1 -Wno-fatal -Wno-lint -Wno-style --top-module kbd_decode -GTMO_CLKS=30 -Mdir $W $R/io/kbd_decode_v0.1.sv $R/io/test/tb_dec_v0.1.cpp >$W.log 2>&1 || { tail -20 $W.log; exit 1; }
$W/Vkbd_decode; rc=$?; rm -rf $W $W.log; exit $rc
