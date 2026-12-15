#!/bin/sh
# build_os9_v0.2.sh  版: 0.2（v0.1 から: etime_v0.2 を追加） / 旧 0.1  作成: 2026-12-12  ライセンス: MIT
# 6809 側ソフト（xlink・x0）のアセンブル。使い方: build_os9_v0.1.sh <出力ディレクトリ>
# 必要: a09（A09=...、既定 /export/nas/archives/sim09/tools/a09）、NitrOS-9 の定義（DEFS=.../nitros9-code/defs、読むだけ）
set -e
H=$(cd "$(dirname "$0")" && pwd); OUT=${1:?output directory}
A09=${A09:-/export/nas/archives/sim09/tools/a09}; DEFS=${DEFS:-/export/nas/archives/sim09/os9/nitros9-code/defs}
mkdir -p "$OUT"; OUT=$(cd "$OUT" && pwd); cd "$H"
# a09 はエラーの後に「Continue?」と聞いて待つので n を答える
for m in xlink_v0.1 x0_v0.1 xtest_v0.1 xrun_v0.1 etime_v0.2; do
  echo n | "$A09" -I "$DEFS/" -I "$H/" -l "$OUT/$m.lst" -o "$OUT/$m" "$m.asm"
done
# cpm（Matenro 由来、cpm/ 以下）
echo n | "$A09" -I "$DEFS/" -I "$H/" -I "$H/cpm/" -l "$OUT/cpm_v0.1.lst" -o "$OUT/cpm_v0.1" "$H/cpm/cpm_v0.1.asm"
ls -l "$OUT/cpm_v0.1"
ls -l "$OUT/xlink_v0.1" "$OUT/x0_v0.1" "$OUT/xtest_v0.1" "$OUT/xrun_v0.1"
# Z80 の試験プログラム（Matenro の tools/z80asm.py、読むだけ）
Z80ASM=${Z80ASM:-/export/nas/archives/matenro/tools/z80asm.py}
python3 -I "$Z80ASM" "$H/sumz80_v0.1.asm" -o "$OUT/sumz80_v0.1"
ls -l "$OUT/sumz80_v0.1"
python3 -I "$Z80ASM" "$H/hello_v0.1.asm" -o "$OUT/hello_v0.1"
ls -l "$OUT/hello_v0.1"
