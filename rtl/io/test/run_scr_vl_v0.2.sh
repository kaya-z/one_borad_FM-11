#!/bin/sh
# run_scr_vl_v0.1.sh 版0.2 dbg_pc_tx v0.5 画面ダンプ試験（DIV=8、WIN=10 で高速化）
R=/export/nas/archives/FM-11/one_borad_FM-11/rtl; W=/tmp/claude-1000/s/850502319243/scratchpad/scr1
verilator --cc --exe --build -j 4 -O1 -Wno-fatal -Wno-lint -Wno-style --top-module dbg_pc_tx -GDIV=16\'d8 -GWIN=20 -Mdir $W $R/io/dbg_pc_tx_v0.6.sv $R/io/uart_tx_v0.1.sv $R/io/test/tb_scr_v0.2.cpp >$W.log 2>&1 || { tail -20 $W.log; exit 1; }
$W/Vdbg_pc_tx; rc=$?; rm -rf $W $W.log; exit $rc
