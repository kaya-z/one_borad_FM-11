#!/bin/sh
# run_sub_trace_v0.1.sh  版: 0.1  作成: 2026-12-11  sub_trace v0.1 の単体試験（Verilator）。使い方: run_sub_trace_v0.1.sh <作業ディレクトリ>
W=${1:?usage: $0 <workdir>}; D=$(cd "$(dirname "$0")" && pwd); rm -rf "$W"
verilator --cc --exe --build -O1 --top-module sub_trace -Wno-fatal -Wno-lint -Wno-style -Mdir "$W" "$D/../sub_trace_v0.1.sv" "$D/tb_sub_trace_v0.1.cpp" > "$W.log" 2>&1 || { tail -20 "$W.log"; exit 2; }
"$W/Vsub_trace"
