#!/bin/sh
# pnr_tn20k_v0.2.sh 版: 0.2（v0.1 から: 終了時に .fs と run.log の ERROR を検査し、PNR FAIL / PNR OK を出す。失敗で終了コード 1）
# pnr_tn20k_v0.1.sh  版: 0.1（route_option 1 を既定にした: sys54 Fmax 54.1 → 61.5 MHz）  作成: 2026-12-06  ライセンス: MIT
# Tang Nano 20K トップの合成 + P&R。使い方: pnr_tn20k_v0.1.sh <作業ディレクトリ> [トップ] [ver]
# 例: pnr_tn20k_v0.1.sh $SCRATCH/pnr5 tn20k/tn20k_top_v0.4.sv v0.4   （結果は <作業>/impl/pnr/fm11.rpt.txt, fm11.tr）
PRJ=$(cd "$(dirname "$0")/.." && pwd); R=$PRJ/rtl; D=$1; TOP=${2:-tn20k/tn20k_top_v0.4.sv}; V=${3:-v0.4}
rm -rf $D; mkdir -p $D; cp $R/subcpu/*.hex $D/; cd $D || exit 1
SRCS=${SRCS:-"top/fm11_main_top_v0.27.v top/fm11_storage_v0.2.v subcpu/mc6809u_v0.5.v sub/fm11_sub_v0.10.v loader/ldr_regs_v0.2.v blk/blk_svc_v0.2.v fdc/fdc_pos_v0.1.v fdc/fdc_mb8877_v0.3.v dmac/dmac_v0.2.v mdc/fm11_mdc_v0.2.v io/uart_rx_v0.1.sv io/uart_tx_v0.1.sv io/beep_i2s_v0.1.sv io/dbg_pc_tx_v0.7.sv io/kbd_decode_v0.1.sv io/fm11_kbd_v0.5.sv io/i8251_v0.1.sv sdram/sdram_ctrl_v0.5.sv sdram/sdram_ports_v0.4.sv ptm/ptm6840_v0.2.sv video/fm11_video_v0.3.sv video/tmds_enc_v0.1.sv video/vid_text_v0.3.sv"}
{ echo "set_device GW2AR-LV18QN88C8/I7 -name GW2AR-18C"; echo "add_file -type verilog $R/$TOP"
for f in $SRCS; do echo "add_file -type verilog $R/$f"; done
echo "add_file -type verilog $R/sd/sd_spi_v0.1.v"
echo "add_file -type cst $R/tn20k/tn20k_${CV:-$V}.cst"; echo "add_file -type sdc $R/tn20k/tn20k_$V.sdc"
echo "set_option -top_module tn20k_top"; echo "set_option -verilog_std sysv2017"; echo "set_option -output_base_name fm11"
echo "set_option -rw_check_on_ram 1"; echo "set_option -place_option 1"; echo "set_option -route_option 1"; echo "set_option -gen_text_timing_rpt 1"
[ -n "$PNR_EXTRA" ] && echo "$PNR_EXTRA"
for o in sspi ready done mspi; do echo "set_option -use_${o}_as_gpio 1"; done; echo "run all"; } > build.tcl
QT_QPA_PLATFORM=minimal timeout 1500 /usr/local/IDE/bin/gw_sh build.tcl > run.log 2>&1
# v0.2: 失敗の検査（2026-12-13 の kaizen）。.fs が無い・空、または run.log に ERROR があれば、PNR FAIL を出して終了コード 1
if [ ! -s impl/pnr/fm11.fs ] || grep -q "ERROR" run.log; then echo "PNR FAIL: $(grep -m3 -h 'ERROR\|while executing\|add_file' run.log | tr '\n' ' ')"; echo "  詳細: $D/run.log"; exit 1; fi
echo "PNR OK: $D/impl/pnr/fm11.fs"
grep -h "Logic  \|BSRAM  " impl/pnr/fm11.rpt.txt | head -2; grep -A3 "2.3 Max Frequency" impl/pnr/fm11.tr | tail -0; sed -n '/^2.3 Max Frequency/,/^2.4/p' impl/pnr/fm11.tr | head -8
