#!/bin/sh
# run_i8251_loop_vl_v0.1.sh  版: 0.1  作成: 2026-12-13  ライセンス: MIT
# i8251（RS-232C ch0）のループバック試験を Verilator で実行する。
PRJ=$(cd "$(dirname "$0")/../../.." && pwd); R=$PRJ/rtl; W=${W:-${FM11_WORK:-/tmp/fm11work}/i8251loop}
verilator --cc --exe --build -j 8 -O2 -Wno-fatal -Wno-lint -Wno-style --top-module i8251 -Mdir $W --no-timing \
  $R/io/i8251_v0.1.sv $R/io/uart_rx_v0.1.sv $R/io/uart_tx_v0.1.sv $R/io/test/tb_i8251_loop_v0.1.cpp >$W.log 2>&1 || { tail -20 $W.log; exit 1; }
$W/Vi8251; rc=$?; rm -rf "$W" "$W.log"; exit $rc
