#!/bin/sh
# run_subirq_vl_v0.1.sh  版: 0.1  作成: 2026-12-14  fm11_sub の割り込み試験（Verilator）。SUB=fm11_sub の版（既定 v0.15）。A09 = アセンブラ
D=$(cd "$(dirname "$0")" && pwd); R=$D/../..; SUB=${SUB:-$R/sub/fm11_sub_v0.15.v}; A09=${A09:-/export/nas/archives/sim09/tools/a09}
W=$(mktemp -d) || exit 1
echo n | $A09 -l /dev/null -o "$W/rom.bin" "$D/subirq_v0.1.asm" > /dev/null 2>&1; [ -s "$W/rom.bin" ] || { echo "a09 failed"; rm -rf "$W"; exit 2; }
verilator --cc --exe --build -j 8 -O2 -Wno-fatal -Wno-lint -Wno-style -I"$R/subcpu" -GBRK_CLKS=20000 -GUCODE_FILE="\"$R/subcpu/ucode_v0.1.hex\"" -GENTRY_FILE="\"$R/subcpu/entry_v0.1.hex\"" -GROUTES_FILE="\"$R/subcpu/routes_v0.1.hex\"" --top-module fm11_sub -Mdir "$W" "$SUB" "$R/subcpu/mc6809u_v0.5.v" "$D/tb_subirq_vl_v0.1.cpp" > "$W/build.log" 2>&1 || { tail -20 "$W/build.log"; rm -rf "$W"; exit 2; }
"$W/Vfm11_sub" "$W/rom.bin"; r=$?; rm -rf "$W"; exit $r
