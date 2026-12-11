#!/bin/sh
# hwtrial_v0.1.sh  版: 0.1  作成: 2026-12-11  ライセンス: MIT
# 実機試験: ビットストリームを SRAM にだけ書き込み（openFPGALoader -m。フラッシュは変えない）、起動させて F-BASIC のキー応答を判定する。
# 判定: (1) 85 秒後の状態行（F4FB = キー待ち）、(2) main が $EE00 に入った窓の sub PC 範囲と i: 欄（4 バイト目 = FIRQ 立ち上がり回数）、
#       (3) CR を 6 秒間隔で 3 回 → PRINT 123*3 → 画面ダンプに " 369" があるか。
# 使い方: hwtrial_v0.1.sh <.fs> <ラベル>
#   前提: tools/uart_log_v0.1.py で記録中であること（記録ファイル = 環境変数 FM11_ULOG、既定 $FM11_WORK/uart.log）。端末 FM11_TTY（既定 /dev/ttyUSB1）。
T=$(cd "$(dirname "$0")" && pwd); W=${FM11_WORK:-/tmp/fm11work}; L=${FM11_ULOG:-$W/uart.log}; TTY=${FM11_TTY:-/dev/ttyUSB1}; t=$T/sendkey_v0.1.sh
off=$(stat -c %s $L) || exit 1
openFPGALoader -m "$1" > $W/hw_load.log 2>&1 || { echo "$2 LOAD FAIL"; tail -3 $W/hw_load.log; exit 1; }
sleep 85
now=$(date +%s); lt=$(tail -1 $L | cut -d. -f1); [ $((now-lt)) -gt 5 ] && { echo "$2 UART STALE"; exit 1; }
seg=$(tail -c +$((off+1)) $L | grep -a ' M[0-9A-F]\{4\}-')
ee=$(echo "$seg" | grep -a ' MEE' | head -1 | cut -d' ' -f2-4)
eei=$(echo "$seg" | grep -a ' MEE' | head -1 | grep -o 'i:[0-9A-F]*')
boot=$(echo "$seg" | tail -1 | cut -d' ' -f2-3)
txt=no
case "$boot" in *F4FB*)
  for i in 1 2 3; do $t $TTY cr; sleep 6; done
  $t $TTY text:'PRINT 123*3'; $t $TTY cr; sleep 4
  FM11_TTY=$TTY python3 $T/uart_dump_v0.1.py $L scr > $W/hw_scr_$2.txt 2>&1; grep -q ' 369' $W/hw_scr_$2.txt && txt=ok ;;
esac
echo "$2 boot[$boot] EE[$ee $eei] text=$txt"
