#!/usr/bin/env python3
# os9push_v0.1.py  版: 0.1  作成: 2026-12-12  ライセンス: MIT
# OS-9 のシェルへ、キー入力（UART）でファイルを送る。バイナリを S1 レコードの文字にして `build` で書き、`exbin` で戻す。
# 使い方: os9push_v0.1.py [--dry] <端末> <ファイル>...      （OS-9 がシェルのプロンプトで待っていること）
# 送ったあとに、`load -d <名前>` で読み込む。FM-11 側のキー FIFO は 32 個なので、1 文字ずつ PACE 秒（既定 0.08；行末の待ち LINEWAIT 既定 1.0 秒）空ける。
import sys, os, time, termios
def srec(data, step=24):
    out = []
    for o in range(0, len(data), step):
        c = data[o:o+step]; n = len(c) + 3
        b = bytes([n, o >> 8 & 255, o & 255]) + c
        out.append('S1%s%02X' % (b.hex().upper(), (~sum(b)) & 255))
    out.append('S9030000FC')
    return out
def main():
    a = sys.argv[1:]; dry = False
    if a and a[0] == '--dry': dry = True; a = a[1:]
    tty, files = a[0], a[1:]
    pace = float(os.environ.get('PACE', '0.08'))
    lw = float(os.environ.get('LINEWAIT', '1.0'))   # build は 1 行ごとにディスクへ書くので、行の後に待つ（キー FIFO が溢れる）
    script = []                                  # (文字列, 行末の待ち)
    for f in files:
        name = os.path.basename(f).split('_v')[0]
        recs = srec(open(f, 'rb').read())
        script.append('del %s.s' % name)         # 前回の残りがあれば消す（無ければエラーが出るだけ）
        script.append('build %s.s' % name)
        script += recs
        script.append('')                        # 空行で build を終える
        if os.environ.get('REPLACE'):
            script.append('del %s' % name)       # REPLACE=1: 既存のファイルを置き換える
        script.append('exbin %s.s %s' % (name, name))
        script.append('del %s.s' % name)
    if dry:
        print('\n'.join(script)); print('chars:', sum(len(l) + 1 for l in script)); return
    fd = os.open(tty, os.O_RDWR | os.O_NOCTTY)
    at = termios.tcgetattr(fd); at[0] = 0; at[1] = 0; at[2] = termios.CS8 | termios.CREAD | termios.CLOCAL; at[3] = 0
    at[4] = at[5] = termios.B115200; termios.tcsetattr(fd, termios.TCSANOW, at)
    for l in script:
        for ch in l: os.write(fd, ch.encode()); time.sleep(pace)
        os.write(fd, b'\r'); time.sleep(1.5 if l.startswith(('exbin', 'del', 'build')) else lw)
main()
