#!/usr/bin/env python3
# uart_dump_v0.1.py  版: 0.1  作成: 2026-12-11  ライセンス: MIT
# デバッグ UART にダンプ要求の 1 バイトを送り（scr = 0xFD: テキスト画面、gb = 0xFC: 行バッファ）、uart_log_v0.1.py の記録に出たブロックを表示する。
# 使い方: uart_dump_v0.1.py <記録ファイル> scr|gb [端末（既定 FM11_TTY または SIPEED の if01）]
import os, sys, time
L = sys.argv[1]; kind = sys.argv[2]
d = sys.argv[3] if len(sys.argv) > 3 else os.environ.get('FM11_TTY', '/dev/serial/by-id/usb-SIPEED_USB_Debugger_2025030317-if01-port0')
b, st, en = {'scr': (b'\xfd', '[SCR]', '[/SCR]'), 'gb': (b'\xfc', '[GB]', '[/GB]')}[kind]
off = os.path.getsize(L); fd = os.open(d, os.O_WRONLY | os.O_NOCTTY); os.write(fd, b); os.close(fd)
t = time.time() + 10
while time.time() < t:
    time.sleep(0.3); s = open(L, 'rb').read()[off:].decode('latin1')
    txt = '\n'.join(l.split(' ', 1)[1] if ' ' in l else '' for l in s.split('\n'))
    i = txt.find(st); j = txt.find(en)
    if i >= 0 and j > i: print(txt[i:j + len(en)]); sys.exit(0)
print('NO DUMP'); sys.exit(1)
