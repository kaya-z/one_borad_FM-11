#!/bin/sh
# mkimg_os9_v0.2.sh  版: 0.2（v0.1 から: 環境変数 DEST = ファイルを書くディレクトリ（例 /d0/CMDS）。書き込みの前に chd し、最後に chd /d0 で戻す） / 旧 0.1  作成: 2026-12-12  ライセンス: MIT
# OS-9 のディスク・イメージに、ファイル（モジュールなど）を書き込んだ新しいイメージを作る。
# 方法: Fm11gtk を画面なし（--headless）で動かして OS-9 を起動し、`build`（S レコード）と `exbin` で、イメージの中にファイルを作る。
#       元のイメージは変えない。実機へ送るキー入力より速く、取りこぼしも無い。
# 使い方: mkimg_os9_v0.1.sh <元イメージ> <出力イメージ> <ファイル>...      ファイル名は、`_v` の前がイメージ内の名前になる
# 環境変数: FM11（Fm11gtk の実行ファイル。既定 /export/nas/archives/FM-11/emulator/Fm11gtk/fm11）、FRAMES（既定 60000）
set -e
BASE=${1:?base image}; OUT=${2:?output image}; shift 2
FM11=${FM11:-/export/nas/archives/FM-11/emulator/Fm11gtk/fm11}; FRAMES=${FRAMES:-60000}
H=$(cd "$(dirname "$0")" && pwd)
W=$(mktemp -d); trap 'rm -rf "$W"' EXIT
cp "$BASE" "$W/img"
python3 "$H/os9push_v0.1.py" --dry /dev/null "$@" | grep -v '^chars' > "$W/script"
python3 - "$W/script" > "$W/keys" <<'P'
import sys
L=[l.rstrip('\n') for l in open(sys.argv[1])]
import os
if not os.environ.get('REPLACE'):   # REPLACE=1: 既存のファイルを置き換える（del を残す）
    L=[l for i,l in enumerate(L) if not (l.startswith('del ') and i+1<len(L) and L[i+1].startswith('build '))]   # 書き込み前の del は不要
D=os.environ.get('DEST')
pre=('chd '+D+'|') if D else ''
post=('|chd /d0') if D else ''
print('||||||||||'+pre+'|'.join(L)+post+'|dir|', end='')
P
"$FM11" --mute --fast --headless "$FRAMES" "$W/out.ppm" -f0 "$W/img" --keyat 2800 --keygap 14 --keys "$(cat "$W/keys")" --text "$W/out.txt" 2> "$W/err" || true
cp "$W/img" "$OUT"
echo "--- 画面（最後の部分）"; tail -12 "$W/out.txt"
