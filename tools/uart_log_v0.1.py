#!/usr/bin/env python3
# uart_log_v0.1.py  版: 0.1  作成: 2026-12-11  ライセンス: MIT
# デバッグ UART（BL616 の 2 番目のシリアル、115200 8N1）を開いたまま読み続け、行ごとに UNIX 時刻を付けてファイルへ追記する。
# 使い方: uart_log_v0.1.py <記録ファイル> [端末（既定 環境変数 FM11_TTY または SIPEED の if01）]
# 注意: 同じ端末を minicom などほかのプログラムが開いていると、受信データを取り合って行が崩れる。先に閉じること。
import os, sys, time, termios, select
d = sys.argv[2] if len(sys.argv) > 2 else os.environ.get('FM11_TTY', '/dev/serial/by-id/usb-SIPEED_USB_Debugger_2025030317-if01-port0')
fd = os.open(d, os.O_RDWR | os.O_NOCTTY | os.O_NONBLOCK)
a = termios.tcgetattr(fd); a[0] = 0; a[1] = 0; a[2] = termios.CS8 | termios.CREAD | termios.CLOCAL; a[3] = 0; a[4] = a[5] = termios.B115200
termios.tcsetattr(fd, termios.TCSANOW, a)
out = open(sys.argv[1], 'ab', buffering=0); buf = b''
while True:
    r, _, _ = select.select([fd], [], [], 0.5)
    if r:
        try: buf += os.read(fd, 65536)
        except BlockingIOError: pass
        while b'\n' in buf:
            l, buf = buf.split(b'\n', 1); out.write(b'%.2f ' % time.time() + l + b'\n')
        if len(buf) > 8192: out.write(b'%.2f ' % time.time() + buf + b'\n'); buf = b''
