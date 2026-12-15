#!/bin/sh
# mkstd_os9_v0.1.sh  版: 0.1  作成: 2026-12-16  ライセンス: MIT
# OS-9 の「標準ディスク」を作る: 土台のイメージに、測定・試験の標準ツールを /d0/CMDS に入れる。
#   標準ツール: etime（所要時間）、cpubusy（6809 の負荷）、race・duo（6809 と Z80 の競走）、dhry（Dhrystone）、gtest、ftail。
#   /d0 の直下（x0・xlink・cpm・hello・era.com・ren.com など）は、土台に入っている。
# 使い方: sh mkstd_os9_v0.1.sh <土台のイメージ> <出力イメージ>      （build/os9_v0.1 と build/os9_v0.2 のバイナリを使う）
# 前提: 各バイナリは build_os9_v0.2.sh などで作ってある。cpm は土台に入っている最新のものを使う。
set -e
BASE=${1:?base image}; OUT=${2:?output image}
H=$(cd "$(dirname "$0")/.." && pwd); B1=$H/build/os9_v0.1
for f in etime_v0.2 cpubusy_v0.3 race_v0.5 duo_v0.2 dhry_v2.1 gtest_v0.1 ftail_v0.1; do
  [ -f "$B1/$f" ] || { echo "無い: $B1/$f" >&2; exit 1; }
done
FRAMES=${FRAMES:-600000} DEST=/d0/CMDS REPLACE=1 sh "$H/os9/mkimg_os9_v0.2.sh" "$BASE" "$OUT" \
  "$B1/etime_v0.2" "$B1/cpubusy_v0.3" "$B1/race_v0.5" "$B1/duo_v0.2" "$B1/dhry_v2.1" "$B1/gtest_v0.1" "$B1/ftail_v0.1"
