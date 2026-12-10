#!/bin/sh
# run_boot_vl_v0.11.sh 版0.11 (top v0.14 LOADER_EN=0): top v0.12 + tb_boot_vl_v0.7 のビルドと実行（ブート + 映像取り込み）
PRJ=$(cd "$(dirname "$0")/../../.." && pwd); R=$PRJ/rtl; W=${W:-${FM11_WORK:-/tmp/fm11work}/bt31}; E=${FM11_EXT:?FM11_EXT に Fm11gtk と diskimage の親ディレクトリを指定}; S=${S:-${FM11_WORK:-/tmp/fm11work}}
EM=$E/emulator/Fm11gtk/fpga/rtl
verilator --cc --exe --build -j 8 -O2 --public-flat-rw -Wno-fatal -Wno-lint -Wno-style --top-module fm11_main_top -I$R/subcpu -Mdir $W --no-timing -GCE_PERIOD=27 -GCLKS_PER_US=54 -GFDC_FAST=1 -GSDRAM_INIT=200 -GLOADER_EN=0 -LDFLAGS -lz \
 $R/top/fm11_main_top_v0.18.v $R/top/fm11_storage_v0.1.v $R/subcpu/mc6809u_v0.3.v $R/sub/fm11_sub_v0.8.v $R/blk/blk_svc_v0.1.v $R/dmac/dmac_v0.1.v $R/fdc/fdc_mb8877_v0.2.v $R/fdc/fdc_pos_v0.1.v $R/io/uart_rx_v0.1.sv $R/io/uart_tx_v0.1.sv $R/io/fm11_kbd_v0.2.sv $R/io/i8251_v0.1.sv $R/loader/ldr_regs_v0.2.v $R/mdc/fm11_mdc_v0.2.v $R/ptm/ptm6840_v0.2.sv $R/sdram/sdram_ctrl_v0.4.sv $R/sdram/sdram_ports_v0.4.sv $R/video/fm11_video_v0.2.sv $R/video/tmds_enc_v0.1.sv $R/video/vid_text_v0.3.sv $R/sd/sd_spi_v0.1.v \
 $R/top/test/tb_boot_vl_v0.14.cpp >$W.log 2>&1 || { tail -20 $W.log; exit 1; }
cd $R/subcpu; POST=${POST:-60000000} IOLOG=1 TMAX=${TMAX:-60000000} timeout 3400 $W/Vfm11_main_top +ROM=$S/boot_sim.rom +FD=$E/diskimage/fb2hd00.img +SUBE=$PRJ/sdcard/SUBSYSE.ROM +SUB=$PRJ/sdcard/SUBSYS.ROM +ANK=$S/ank.bin > $S/hd1.out 2>&1
