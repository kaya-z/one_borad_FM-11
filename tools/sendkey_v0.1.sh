#!/bin/sh
# sendkey_v0.1.sh 版0.1（text: は 1 文字ずつ PACE 秒（既定 0.06）間隔で送る。FM-11 側のキー FIFO は 32 個で、満杯だと捨てるため）  作成: 2026-12-08  ライセンス: MIT
# FM-11 ワンボードへキーを送る（BL616 の UART 115200 8N1）。使い方: sendkey_v0.1.sh <端末> <キー名>
# キー名: up down left right home ins del end pgup pgdn f1..f12 shift-up ctrl-right esc break text:<文字列> cr
# 例: sendkey_v0.1.sh /dev/ttyUSB1 up
P=$1; K=$2
stty -F "$P" 115200 cs8 -parenb -cstopb raw -echo
case "$K" in
 up) printf '\033[A';; down) printf '\033[B';; right) printf '\033[C';; left) printf '\033[D';;
 home) printf '\033[H';; ins) printf '\033[2~';; del) printf '\033[3~';; end) printf '\033[4~';;
 pgup) printf '\033[5~';; pgdn) printf '\033[6~';;
 f1) printf '\033OP';; f2) printf '\033OQ';; f3) printf '\033OR';; f4) printf '\033OS';;
 f5) printf '\033[15~';; f6) printf '\033[17~';; f7) printf '\033[18~';; f8) printf '\033[19~';;
 f9) printf '\033[20~';; f10) printf '\033[21~';; f11) printf '\033[23~';; f12) printf '\033[24~';;
 shift-up) printf '\033[1;2A';; ctrl-right) printf '\033[1;5C';;
 esc) printf '\033';; break) printf '\376\002\001';; cr) printf '\r';;
 text:*) T="${K#text:}"; while [ -n "$T" ]; do C=$(printf '%s' "$T" | cut -c1); printf '%s' "$C" > "$P"; T=${T#?}; sleep ${PACE:-0.06}; done;;
 *) echo "unknown key $K" >&2; exit 1;;
esac > "$P"
