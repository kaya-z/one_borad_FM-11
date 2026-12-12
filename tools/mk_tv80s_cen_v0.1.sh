#!/bin/sh
# mk_tv80s_cen_v0.1.sh  版: 0.1  作成: 2026-12-12  ライセンス: MIT
# TV80（hutch31/tv80、MIT）の tv80s.v から tv80s_cen.v を作る。コアのクロック・イネーブルをポート cen_i にし、
# バス包みのレジスタ（RD、WR、MREQ、IORQ、データ・ラッチ）は upd_i のときだけ更新する。
# 出典: Matenro（kaya-z/matenro、MIT）の fpga/sim/mk_tv80s_cen.sh と同じ置換。
#   使い方: tools/mk_tv80s_cen_v0.1.sh <tv80 の rtl/core> <出力 .v>
[ -f "$1/tv80s.v" ] || { echo "no tv80s.v in $1"; exit 2; }
LC_ALL=C.UTF-8 python3 -c '
import sys
s = open(sys.argv[1], encoding="utf-8").read()
def rep(a, b):
    global s
    assert s.count(a) == 1, a
    s = s.replace(a, b)
rep("module tv80s ", "module tv80s_cen ")
rep("reset_n, clk, wait_n, int_n", "reset_n, clk, cen_i, upd_i, wait_n, int_n")
rep("  input         clk;", "  input         clk;\n  input         cen_i;\n  input         upd_i;")
rep("  assign    cen = 1;", "  assign    cen = cen_i;")
rep("      else\n        begin\n          rd_n <= `TV80DELAY 1\x27b1;", "      else if (upd_i)\n        begin\n          rd_n <= `TV80DELAY 1\x27b1;")
open(sys.argv[2], "w", encoding="utf-8").write("// 生成物（tools/mk_tv80s_cen_v0.1.sh）。元: TV80 tv80s.v（MIT）\n" + s)
' "$1/tv80s.v" "$2"
