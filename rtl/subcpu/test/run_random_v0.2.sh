#!/bin/sh
# run_random_v0.2.sh  版: 0.2（v0.1 から: BA/BS 列（6,7 列目）を比較から外す。v0.5 は CWAI/SYNC 待ち中の HALT 応答として BA=BS=1 を出し、C モデルは出さないため）  v0.1 版: 0.1  作成: 2026-12-06  ランダムメモリ+割り込みピン刺激で C モデルと RTL を比較
# 使い方: run_random_v0.1.sh シード 開始 終了 サイクル数 [割り込み 0/1] [RTL-sim の rtl ディレクトリ]
B=${BIAS:-0}
S0=${1:-1}; S1=${2:-1}; N=${3:-3000}; I=${4:-1}; R=${5:-${RTLSIM:?RTLSIM に RTL-sim のディレクトリを指定}/rtl}
cd "$(dirname "$0")" || exit 1
T=$(mktemp -d) || exit 1
cc -O1 -I"$R" -o "$T/ref" ref_trace_v0.1.c "$R/mc6809.c" "$R/mc6809_ucode.c" || { rm -rf "$T"; exit 1; }
sed "s/NCYC = [0-9]*/NCYC = $N/;s#PINS = \"\"#PINS = \"$T/pins.hex\"#;s#PROG = \"prog_v0.1.hex\"#PROG = \"$T/prog.hex\"#" tb_v0.1.v > "$T/tb.v"
iverilog -g2012 -I.. -o "$T/sim" "$T/tb.v" ../${DUT:-mc6809u_v0.2.v} || { rm -rf "$T"; exit 1; }
bad=0
for sd in $(seq $S0 $S1); do
  python3 -I gen_random_v0.1.py "$sd" "$T/prog.hex" "$T/pins.hex" "$N" "$I" "$B"
  "$T/ref" "$T/prog.hex" "$N" "$T/pins.hex" > "$T/ref.txt"
  vvp "$T/sim" | grep -v 'WARNING\|^MAXBUSY' > "$T/rtl.txt"
  awk '{$6="-";$7="-";print}' "$T/ref.txt" > "$T/ref2.txt"; awk '{$6="-";$7="-";print}' "$T/rtl.txt" > "$T/rtl2.txt"
  if diff "$T/ref2.txt" "$T/rtl2.txt" > "$T/d.txt"; then echo "seed $sd OK"; else echo "seed $sd MISMATCH (first diff line $(head -1 $T/d.txt))"; bad=1; cp "$T/ref.txt" "$T/../s3_ref.txt"; cp "$T/rtl.txt" "$T/../s3_rtl.txt"; fi
done
rm -rf "$T"; exit $bad
