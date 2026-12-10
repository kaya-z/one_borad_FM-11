#!/bin/sh
# run_test_v0.1.sh  版: 0.1  作成: 2026-12-06  C モデル(RTL-sim)と Verilog のバスサイクル単位トレース比較
# 使い方: run_test_v0.1.sh [RTL-sim の rtl ディレクトリ] [サイクル数]
R=${1:-${RTLSIM:?RTLSIM に RTL-sim のディレクトリを指定}/rtl}; N=${2:-200}
cd "$(dirname "$0")" || exit 1
T=$(mktemp -d) || exit 1
cc -O1 -I"$R" -o "$T/ref" ref_trace_v0.1.c "$R/mc6809.c" "$R/mc6809_ucode.c" || { rm -rf "$T"; exit 1; }
"$T/ref" prog_v0.1.hex "$N" > "$T/ref.txt"
sed "s/NCYC = [0-9]*/NCYC = $N/" tb_v0.1.v > "$T/tb.v"
iverilog -g2012 -I.. -o "$T/sim" "$T/tb.v" ../${DUT:-mc6809u_v0.2.v} || { rm -rf "$T"; exit 1; }
vvp "$T/sim" | grep -v WARNING > "$T/rtl_raw.txt"
grep '^MAXBUSY' "$T/rtl_raw.txt"; grep -v '^MAXBUSY' "$T/rtl_raw.txt" > "$T/rtl.txt"
if diff "$T/ref.txt" "$T/rtl.txt" > "$T/d.txt"; then echo "IDENTICAL ($N cycles)"; r=0; else head -20 "$T/d.txt"; echo MISMATCH; r=1; fi
rm -rf "$T"; exit $r
