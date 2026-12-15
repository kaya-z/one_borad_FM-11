#!/bin/sh
# run_ptm_vl_v0.3.sh  版: 0.3（v0.2 から: ptm6840 v0.3、試験台 v0.3。2026-12-14）
# run_ptm_vl_v0.2.sh  版: 0.2  作成: 2026-12-06  ptm6840 の Verilator 試験
D=$(cd "$(dirname "$0")" && pwd); W=$(mktemp -d) || exit 1
verilator --cc --exe --build -j 8 -O2 -Wno-fatal -Wno-lint -Wno-style --top-module ptm6840 -Mdir "$W" --no-timing "$D/../ptm6840_v0.3.sv" "$D/tb_ptm_vl_v0.3.cpp" > "$W/build.log" 2>&1 || { tail -20 "$W/build.log"; rm -rf "$W"; exit 1; }
"$W/Vptm6840"; r=$?; rm -rf "$W"; exit $r
