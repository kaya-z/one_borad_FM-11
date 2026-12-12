#!/bin/sh
# run_z80bd_vl_v0.2.sh  版: 0.2（v0.1 から: ボード v0.2 を使う）  作成: 2026-12-12  fm11_z80bd の Verilator 単体試験（S1）
#   使い方: rtl/z80/test/run_z80bd_vl_v0.2.sh [TV80 の rtl/core（既定 ext/tv80/rtl/core）]
set -e
R=$(cd "$(dirname "$0")/../../.." && pwd); T=${1:-$R/ext/tv80/rtl/core}; B=$R/build/z80bd_s1; mkdir -p $B
sh $R/tools/mk_tv80s_cen_v0.1.sh $T $B/tv80s_cen.v
verilator --binary --timing -Wno-fatal -Wno-lint -Wno-style -I$T --top-module tb -Mdir $B/obj \
  $R/rtl/z80/test/tb_z80bd_v0.1.sv $R/rtl/z80/fm11_z80bd_v0.2.sv $B/tv80s_cen.v \
  $T/tv80_core.v $T/tv80_mcode.v $T/tv80_alu.v $T/tv80_reg.v > $B/build.log 2>&1 || { tail -30 $B/build.log; exit 1; }
$B/obj/Vtb
