#!/bin/sh
# run_rst_vl_v0.1.sh  版: 0.1  作成: 2026-12-10  ライセンス: MIT  外部リセットの取り込み試験（tb_rst_vl_v0.1.cpp）。引数: メイン・トップのファイル（既定 top/fm11_main_top_v0.28.v）
D=$(cd "$(dirname "$0")" && pwd); R=$D/../..; TOP=${1:-top/fm11_main_top_v0.28.v}; W=$(mktemp -d) || exit 1
S="$TOP top/fm11_storage_v0.2.v subcpu/mc6809u_v0.5.v sub/fm11_sub_v0.10.v loader/ldr_regs_v0.2.v blk/blk_svc_v0.2.v fdc/fdc_pos_v0.1.v fdc/fdc_mb8877_v0.3.v dmac/dmac_v0.2.v mdc/fm11_mdc_v0.2.v io/uart_rx_v0.1.sv io/uart_tx_v0.1.sv io/beep_i2s_v0.1.sv io/kbd_decode_v0.1.sv io/fm11_kbd_v0.5.sv io/i8251_v0.1.sv sdram/sdram_ctrl_v0.6.sv sdram/sdram_ports_v0.4.sv ptm/ptm6840_v0.2.sv video/fm11_video_v0.3.sv video/tmds_enc_v0.1.sv video/vid_text_v0.3.sv"
F=""; for s in $S; do F="$F $R/$s"; done
verilator --cc --exe --build -j 8 -O2 --public-flat-rw -Wno-fatal -Wno-lint -Wno-style --top-module fm11_main_top -I$R/subcpu -Mdir "$W" --no-timing -GSDRAM_INIT=200 $F /export/nas/archives/FM-11/emulator/Fm11gtk/fpga/rtl/sd_spi.v "$D/tb_rst_vl_v0.1.cpp" > "$W/build.log" 2>&1 || { tail -20 "$W/build.log"; rm -rf "$W"; exit 2; }
(cd $R/subcpu && "$W/Vfm11_main_top"); r=$?; rm -rf "$W"; exit $r
