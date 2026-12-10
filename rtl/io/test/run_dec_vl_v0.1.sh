#!/bin/sh
# run_dec_vl_v0.1.sh 版0.1 kbd_decode 単体試験
PRJ=$(cd "$(dirname "$0")/../../.." && pwd); R=$PRJ/rtl; W=${FM11_WORK:-/tmp/fm11work}/dec1
verilator --cc --exe --build -j 4 -O1 -Wno-fatal -Wno-lint -Wno-style --top-module kbd_decode -GTMO_CLKS=30 -Mdir $W $R/io/kbd_decode_v0.1.sv $R/io/test/tb_dec_v0.1.cpp >$W.log 2>&1 || { tail -20 $W.log; exit 1; }
$W/Vkbd_decode; rc=$?; rm -rf $W $W.log; exit $rc
