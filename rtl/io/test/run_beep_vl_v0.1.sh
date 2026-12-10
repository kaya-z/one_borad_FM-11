#!/bin/sh
# run_beep_vl_v0.1.sh 版0.1 beep_i2s 単体試験
PRJ=$(cd "$(dirname "$0")/../../.." && pwd); R=$PRJ/rtl; W=${FM11_WORK:-/tmp/fm11work}/beep1
verilator --cc --exe --build -j 4 -O1 -Wno-fatal -Wno-lint -Wno-style --top-module beep_i2s -Mdir $W $R/io/beep_i2s_v0.1.sv $R/io/test/tb_beep_v0.1.cpp >$W.log 2>&1 || { tail -20 $W.log; exit 1; }
$W/Vbeep_i2s; rc=$?; rm -rf $W $W.log; exit $rc
