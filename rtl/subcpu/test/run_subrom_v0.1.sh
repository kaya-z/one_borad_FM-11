#!/bin/sh
# run_subrom_v0.1.sh  版: 0.1  作成: 2026-12-06  実サブ ROM を C モデルと RTL で同時に実行して比較する
# 使い方: run_subrom_v0.1.sh [サイクル数] [割り込み確率] [ROM ディレクトリ] [RTL-sim の rtl]
# ROM(著作権物)は引数のディレクトリから読む。リポジトリに入れない。メモリ: subsys_e.rom -> $B000, subsys.rom -> $C000。$B000 以上は書き込み不可。
N=${1:-50000}; P=${2:-0.002}; ROMD=${3:-${FM11_EXT:?FM11_EXT に Fm11gtk と diskimage の親ディレクトリを指定}/ROM}; R=${4:-${RTLSIM:?RTLSIM に RTL-sim のディレクトリを指定}/rtl}
cd "$(dirname "$0")" || exit 1
T=$(mktemp -d) || exit 1
python3 -I - "$ROMD" "$T/prog.hex" <<'PY' || { rm -rf "$T"; exit 1; }
import sys
m = bytearray(65536)
e = open(sys.argv[1] + '/subsys_e.rom', 'rb').read(); s = open(sys.argv[1] + '/subsys.rom', 'rb').read()
assert len(e) == 4096 and len(s) == 16384, (len(e), len(s))
m[0xB000:0xC000] = e; m[0xC000:0x10000] = s
open(sys.argv[2], 'w').write(''.join('%02x\n' % v for v in m))
PY
python3 -I gen_pins_v0.1.py 1 "$T/pins.hex" "$N" "$P"
cc -O1 -I"$R" -o "$T/ref" ref_trace_v0.1.c "$R/mc6809.c" "$R/mc6809_ucode.c" || { rm -rf "$T"; exit 1; }
"$T/ref" "$T/prog.hex" "$N" "$T/pins.hex" b000 > "$T/ref.txt"
sed "s/NCYC = [0-9]*/NCYC = $N/;s#PINS = \"\"#PINS = \"$T/pins.hex\"#;s#PROG = \"prog_v0.1.hex\"#PROG = \"$T/prog.hex\"#;s/ROMLO = 65536/ROMLO = 16'hB000/" tb_v0.1.v > "$T/tb.v"
iverilog -g2012 -I.. -o "$T/sim" "$T/tb.v" ../${DUT:-mc6809u_v0.2.v} || { rm -rf "$T"; exit 1; }
vvp "$T/sim" | grep -v 'WARNING\|^MAXBUSY' > "$T/rtl.txt"
awk '{print $17}' "$T/ref.txt" | sort -u | wc -l | sed 's/^/distinct upc: /'
awk '{print $15}' "$T/ref.txt" | sort -u | wc -l | sed 's/^/distinct PC: /'
if diff "$T/ref.txt" "$T/rtl.txt" > "$T/d.txt"; then echo "IDENTICAL ($N cycles)"; r=0; else head -10 "$T/d.txt"; echo MISMATCH; r=1; fi
rm -rf "$T"; exit $r
