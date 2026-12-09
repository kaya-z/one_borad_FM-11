#!/bin/sh
# run_vid_vl_v0.2.sh  版: 0.2  作成: 2026-12-06  映像 段階 1 の Verilator 試験。使い方: run_vid_vl_v0.1.sh ANK ROM のパス [PNG 出力パス]
D=$(cd "$(dirname "$0")" && pwd); W=$(mktemp -d) || exit 1
verilator --cc --exe --build -j 8 -O2 --public-flat-rw -Wno-fatal -Wno-lint -Wno-style --top-module vid_test_top -Mdir "$W" --no-timing -LDFLAGS -lz "$D/../vid_text_v0.2.sv" "$D/../tmds_enc_v0.1.sv" "$D/vid_test_top_v0.2.sv" "$D/tb_vid_vl_v0.2.cpp" > "$W/build.log" 2>&1 || { tail -20 "$W/build.log"; rm -rf "$W"; exit 1; }
"$W/Vvid_test_top" +ANK="$1" ${2:++PNG="$2"}; r=$?; rm -rf "$W"; exit $r
