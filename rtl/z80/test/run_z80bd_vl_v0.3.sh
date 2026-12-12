#!/bin/sh
# run_z80bd_vl_v0.3.sh  版: 0.3（v0.2 から: ボード v0.3 と CDC 部品、tb v0.3。zclk の周期を 3 通り（54 MHz・50 MHz・71 MHz）で試す）  作成: 2026-12-12
#   使い方: rtl/z80/test/run_z80bd_vl_v0.3.sh [TV80 の rtl/core（既定 ext/tv80/rtl/core）]
set -e
R=$(cd "$(dirname "$0")/../../.." && pwd); T=${1:-$R/ext/tv80/rtl/core}; B=$R/build/z80bd_v03; mkdir -p $B
sh $R/tools/mk_tv80s_cen_v0.1.sh $T $B/tv80s_cen.v
verilator --binary --timing -Wno-fatal -Wno-lint -Wno-style -I$T --top-module tb -Mdir $B/obj \
  $R/rtl/z80/test/tb_z80bd_v0.3.sv $R/rtl/z80/fm11_cdc_v0.1.sv $R/rtl/z80/fm11_z80bd_v0.3.sv $B/tv80s_cen.v \
  $T/tv80_core.v $T/tv80_mcode.v $T/tv80_alu.v $T/tv80_reg.v > $B/build.log 2>&1 || { tail -30 $B/build.log; exit 1; }
for z in 18518 20000 14085; do $B/obj/Vtb +ZPS=$z | grep -E "period|RESULT|NG|irq after"; done
