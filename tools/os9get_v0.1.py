#!/usr/bin/env python3
# os9get_v0.1.py  版: 0.1  作成: 2026-12-15  ライセンス: MIT
# FM-11 の OS-9 の 2HD ディスク・イメージ（1,021,696 B）から、ファイルを一覧・取り出す（読むだけ）。
#   LSN n = 9,984 + n × 256（docs/FM11AD2P_cpm_fd1_image_study_v0.1.md §3.1）。RBF の FD の区画（FD.SEG）をたどる。
# 使い方: os9get_v0.1.py ls  IMG [DIR]          DIR はルートからのパス（例 T、CMDS）
#         os9get_v0.1.py get IMG PATH OUT        PATH の例: T/PIP.COM
import sys

LSN0 = 9984


def sec(d, n):
    return d[LSN0 + n * 256: LSN0 + n * 256 + 256]


def fdata(d, fdl):
    fd = sec(d, fdl)
    size = int.from_bytes(fd[9:13], 'big'); out = bytearray()
    for i in range(16, 256, 5):
        s = int.from_bytes(fd[i:i + 3], 'big'); c = int.from_bytes(fd[i + 3:i + 5], 'big')
        if c == 0:
            break
        for k in range(c):
            out += sec(d, s + k)
    return fd, bytes(out[:size])


def listdir(d, fdl):
    fd, b = fdata(d, fdl); r = []
    for i in range(0, len(b), 32):
        e = b[i:i + 32]
        if e[0] == 0:
            continue
        n = bytearray()
        for c in e[:29]:
            n.append(c & 0x7F)
            if c & 0x80:
                break
        r.append((n.decode('ascii', 'replace'), int.from_bytes(e[29:32], 'big')))
    return r


def walk(d, path):
    fdl = int.from_bytes(sec(d, 0)[8:11], 'big')
    for p in [x for x in path.split('/') if x]:
        m = [l for n, l in listdir(d, fdl) if n.upper() == p.upper()]
        if not m:
            raise SystemExit(f'{path}: 無い')
        fdl = m[0]
    return fdl


def main(a):
    d = open(a[1], 'rb').read()
    if a[0] == 'ls':
        for n, l in listdir(d, walk(d, a[2] if len(a) > 2 else '')):
            fd = sec(d, l)
            print(f'{n:29s} {int.from_bytes(fd[9:13], "big"):8d}  {"d" if fd[0] & 0x80 else "-"}')
    elif a[0] == 'get':
        fd, b = fdata(d, walk(d, a[2]))
        open(a[3], 'wb').write(b); print(f'{a[2]}: {len(b)} B')
    else:
        raise SystemExit('使い方: os9get_v0.1.py ls IMG [DIR] | get IMG PATH OUT')


if __name__ == '__main__':
    main(sys.argv[1:])
