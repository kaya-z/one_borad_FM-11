#!/bin/sh
# run_irqbusy_vl_v0.1.sh  版: 0.1  作成: 2026-12-13（run_rtitest_vl_v0.1.sh から）  ライセンス: MIT
# RS-232C ch0 ループバック（CPU が実行するプログラム irqbusy_v0.1.asm）を Verilator で実行する。必要: 環境変数 TV80CEN（tools/mk_tv80s_cen_v0.1.sh の出力）
PRJ=$(cd "$(dirname "$0")/../../.." && pwd); R=$PRJ/rtl; W=${W:-${FM11_WORK:-/tmp/fm11work}/rsloop}; A09=${A09:-/export/nas/archives/sim09/tools/a09}
echo n | $A09 -l /dev/null -o $W.rom ${ASM:-$R/top/test/irqbusy_v0.1.asm} >/dev/null 2>&1 || { echo "a09 failed"; exit 2; }
SRCS="top/fm11_main_top_v0.33.v top/fm11_storage_v0.2.v subcpu/mc6809u_v0.5.v sub/fm11_sub_v0.14.v loader/ldr_regs_v0.2.v blk/blk_svc_v0.3.v fdc/fdc_pos_v0.1.v fdc/fdc_mb8877_v0.4.v dmac/dmac_v0.2.v mdc/fm11_mdc_v0.2.v io/uart_rx_v0.1.sv io/uart_tx_v0.1.sv io/beep_i2s_v0.1.sv io/dbg_pc_tx_v0.8.sv io/kbd_decode_v0.1.sv io/fm11_kbd_v0.6.sv io/i8251_v0.1.sv sdram/sdram_ctrl_v0.6.sv sdram/sdram_ports_v0.5.sv ptm/ptm6840_v0.2.sv video/fm11_video_v0.5.sv video/tmds_enc_v0.1.sv video/vid_text_v0.3.sv z80/fm11_cdc_v0.1.sv z80/fm11_z80bd_v0.3.sv"
L=""; for s in $SRCS; do L="$L $R/$s"; done; T=$R/ext; E=$PRJ/ext/tv80/rtl/core
verilator --cc --exe --build -j 8 -O2 --public-flat-rw -Wno-fatal -Wno-lint -Wno-style --top-module fm11_main_top -I$R/subcpu -I$E -Mdir $W --no-timing \
  -GCE_PERIOD=27 -GCLKS_PER_US=54 -GFDC_FAST=1 -GSDRAM_INIT=200 -GLOADER_EN=0 -LDFLAGS -lz $L $TV80CEN $E/tv80_core.v $E/tv80_mcode.v $E/tv80_alu.v $E/tv80_reg.v $R/sd/sd_spi_v0.1.v $R/top/test/tb_rsloop_vl_v0.2.cpp >$W.log 2>&1 || { grep -m5 -i 'error' $W.log | cut -c1-220; exit 1; }
cd $R/subcpu; $W/Vfm11_main_top +ROM=$W.rom; rc=$?; rm -rf "$W" "$W.log" "$W.rom"; exit $rc
