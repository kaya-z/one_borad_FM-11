#!/bin/sh
# run_gfx_vl_v0.2.sh  版: 0.2（v0.1 から: video v0.5・tb v0.2）。元: 版 0.1  グラフィック（段階 3）の Verilator 試験
D=$(cd "$(dirname "$0")" && pwd); W=$(mktemp -d) || exit 1; V=$D/..; S=$V/../sdram
verilator --cc --exe --build -j 8 -O2 --public-flat-rw -Wno-fatal -Wno-lint -Wno-style --top-module gfx_test_top -Mdir "$W" --no-timing "$V/fm11_video_v0.5.sv" "$V/vid_text_v0.3.sv" "$V/tmds_enc_v0.1.sv" "$S/sdram_ctrl_v0.4.sv" "$S/sdram_ports_v0.3.sv" "$D/gfx_test_top_v0.1.sv" "$D/tb_gfx_vl_v0.2.cpp" > "$W/build.log" 2>&1 || { tail -20 "$W/build.log"; rm -rf "$W"; exit 1; }
"$W/Vgfx_test_top"; r=$?; rm -rf "$W"; exit $r
