#!/bin/sh
# run_sdram_vl_v0.8.sh  版: 0.8（v0.7 から: 第 2 引数で ports のファイルを替えられる（既定 sdram_ports_v0.6.sv）。結合は sdram_tb_top v0.4。2026-12-15）
# run_sdram_vl_v0.7.sh  版: 0.7（ctrl v0.6・ports v0.4・tb v0.5（DQ 駆動の検査）。引数で ctrl のファイルを替えられる）  作成: 2026-12-06  SDRAM コントローラ + ポートの Verilator 試験
D=$(cd "$(dirname "$0")" && pwd); W=$(mktemp -d) || exit 1
verilator --cc --exe --build -j 8 -O2 -Wno-fatal -Wno-lint -Wno-style --top-module sdram_tb_top -Mdir "$W" --no-timing "$D/../${1:-sdram_ctrl_v0.6.sv}" "$D/../${2:-sdram_ports_v0.6.sv}" "$D/sdram_tb_top_v0.4.sv" "$D/tb_sdram_vl_v0.5.cpp" > "$W/build.log" 2>&1 || { tail -20 "$W/build.log"; rm -rf "$W"; exit 1; }
"$W/Vsdram_tb_top"; r=$?; rm -rf "$W"; exit $r
