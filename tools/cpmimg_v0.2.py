#!/usr/bin/env python3
# cpmimg_v0.2.py  版: 0.2（v0.1 から: check を強化 — 書き込み後の整合を調べる）/ 旧 0.1  作成: 2026-12-15  ライセンス: MIT
# FM-11 の CP/M（FM CP/M-80、CP/M-09）の 2D ディスク・イメージ（327,680 B）を読む参照モデル。
#   形式（docs/FM11AD2P_cpm_fd1_image_study_v0.1.md §2.2）: 予約 16,384 B、ブロック 2,048 B、DSM = 151、DRM = 127、
#   ディレクトリはブロック 0・1、割り当ては 8 ビット、EXM = 1。イメージ内はシリンダ → 面 → セクタの順でスキュー無し。
#   レコードの引き方は、cpm（os9/cpm/cpmimg_v0.1.asm）と同じ: 読むたびに、名前・ユーザー・エクステントでディレクトリの項目を探す。
# 使い方:
#   cpmimg_v0.2.py ls    IMG                  一覧（ユーザー、名前、レコード数、属性）
#   cpmimg_v0.2.py get   IMG NAME OUT         1 ファイルを取り出す（128 B 単位。CP/M と同じく最後のレコードは丸ごと）
#   cpmimg_v0.2.py getall IMG DIR             全ファイルを取り出す（ユーザー 0 のみ）
#   cpmimg_v0.2.py check IMG                  ブロックの範囲・重複・ディレクトリ領域の使用、EX・RC の規則、同じ組の重複、空き項目（$E5 で埋まる）を調べる
#   cpmimg_v0.2.py blank OUT                  空のイメージ（全部 $E5）を作る
import os, sys

SIZE = 327680
OFF = 16384          # 予約領域
BLS = 2048           # ブロック長
DSM = 151
DRM = 127
EXM = 1
NDIR = DRM + 1
DIRBLK = 2           # ディレクトリのブロック数（AL0 = $C0）


def load(p):
    d = open(p, 'rb').read()
    if len(d) != SIZE:
        raise SystemExit(f'{p}: 大きさが {len(d)} B（{SIZE} B ではない）')
    return d


def entries(d):
    for i in range(NDIR):
        e = d[OFF + i * 32: OFF + i * 32 + 32]
        yield i, e


def ename(e):
    n = bytes(c & 0x7F for c in e[1:9]).decode('ascii', 'replace').rstrip()
    x = bytes(c & 0x7F for c in e[9:12]).decode('ascii', 'replace').rstrip()
    return n + ('.' + x if x else '')


def name11(s):
    s = s.upper()
    n, _, x = s.partition('.')
    if not n or len(n) > 8 or len(x) > 3:
        raise SystemExit(f'名前が 8.3 でない: {s}')
    return (n.ljust(8) + x.ljust(3)).encode('ascii')


def extno(e):                       # エクステント番号 = S2 * 32 + EX
    return (e[14] & 0x3F) * 32 + (e[12] & 0x1F)


def find_entry(d, nm11, user, lx):
    """論理エクステント lx を含む項目（cpm と同じ照合: 名前は属性ビットを除く、EX は EXM を除く）"""
    for i, e in entries(d):
        if e[0] != user:
            continue
        if bytes(c & 0x7F for c in e[1:12]) != nm11:
            continue
        if (extno(e) & ~EXM) == (lx & ~EXM):
            return e
    return None


def read_rec(d, nm11, user, rec):
    """レコード rec（128 B）。無ければ None（ファイルの終わり）"""
    lx = rec >> 7
    e = find_entry(d, nm11, user, lx)
    if e is None:
        return None
    nrec = (extno(e) & EXM) * 128 + e[15]          # この項目にあるレコード数
    ro = rec - (lx & ~EXM) * 128                     # 項目の中のレコード番号
    if ro >= nrec:
        return None
    b = e[16 + (ro >> 4)]
    if b == 0:
        return None
    o = OFF + b * BLS + (ro & 15) * 128
    return d[o:o + 128]


def file_recs(d, nm11, user):
    m = -1
    for i, e in entries(d):
        if e[0] == user and bytes(c & 0x7F for c in e[1:12]) == nm11:
            m = max(m, extno(e) * 128 + e[15])
    return m


def read_file(d, nm11, user=0):
    out = bytearray(); r = 0
    while True:
        x = read_rec(d, nm11, user, r)
        if x is None:
            break
        out += x; r += 1
    return bytes(out)


def files(d):
    seen = []
    for i, e in entries(d):
        if e[0] <= 15 and (e[0], e[1:12]) not in [(u, n) for u, n in seen]:
            if any((c & 0x7F) < 0x20 for c in e[1:12]):
                continue
            seen.append((e[0], bytes(c & 0x7F for c in e[1:12])))
    return seen


def cmd_ls(p):
    d = load(p)
    for u, n in files(d):
        e = next(e for i, e in entries(d) if e[0] == u and bytes(c & 0x7F for c in e[1:12]) == n)
        ro = 'R/O' if e[9] & 0x80 else '   '
        sy = 'SYS' if e[10] & 0x80 else '   '
        print(f'{u:2d} {ename(e):12s} {file_recs(d, n, u):5d} rec {ro} {sy}')


def cmd_get(p, name, out):
    d = load(p); n = name11(name)
    data = read_file(d, n)
    if file_recs(d, n, 0) < 0:
        raise SystemExit(f'{name}: 無い')
    open(out, 'wb').write(data)
    print(f'{name}: {len(data)} B')


def cmd_getall(p, outdir):
    d = load(p); os.makedirs(outdir, exist_ok=True)
    for u, n in files(d):
        if u != 0:
            continue
        nm = n.decode().strip()
        fn = (nm[:8].rstrip() + ('.' + nm[8:].strip() if nm[8:].strip() else '')).replace('/', '_').replace('\\', '_')
        data = read_file(d, n)
        open(os.path.join(outdir, fn), 'wb').write(data)
        print(f'{fn:12s} {len(data):6d} B')


def cmd_check(p):
    d = load(p); used = {}; bad = 0; seen = {}
    for i, e in entries(d):
        if e[0] == 0xE5:                              # 空き項目: 全部 $E5
            if e != b'\xE5' * 32:
                print(f'項目 {i}: 空きなのに $E5 でない中身'); bad += 1
            continue
        if e[0] > 15:
            print(f'項目 {i}: ユーザー {e[0]:02X}（0 ... 15 でも $E5 でもない）'); bad += 1
            continue
        nm = bytes(c & 0x7F for c in e[1:12])
        if any(c < 0x20 or c > 0x7E for c in nm):
            print(f'項目 {i}: 名前に制御文字'); bad += 1
        if e[15] > 128:
            print(f'項目 {i} {ename(e)}: RC = {e[15]}（128 を超える）'); bad += 1
        x = extno(e); grp = x >> 1
        key = (e[0], nm, grp)
        if key in seen:
            print(f'項目 {i} {ename(e)}: 組 {grp} が項目 {seen[key]} と重複'); bad += 1
        seen[key] = i
        al = e[16:32]
        for k, b in enumerate(al):
            if b == 0:
                continue
            if b < DIRBLK or b > DSM:
                print(f'項目 {i} {ename(e)}: ブロック {b} が範囲外'); bad += 1
            elif b in used:
                print(f'項目 {i} {ename(e)}: ブロック {b} が項目 {used[b]} と重複'); bad += 1
            else:
                used[b] = i
    print(f'使用ブロック {len(used)} / {DSM + 1 - DIRBLK}、異常 {bad}')
    return bad


def cmd_blank(out):
    open(out, 'wb').write(b'\xE5' * SIZE)
    print(f'{out}: {SIZE} B（$E5）')


def main(a):
    if len(a) >= 2 and a[0] == 'ls':
        cmd_ls(a[1])
    elif len(a) >= 4 and a[0] == 'get':
        cmd_get(a[1], a[2], a[3])
    elif len(a) >= 3 and a[0] == 'getall':
        cmd_getall(a[1], a[2])
    elif len(a) >= 2 and a[0] == 'check':
        sys.exit(1 if cmd_check(a[1]) else 0)
    elif len(a) >= 2 and a[0] == 'blank':
        cmd_blank(a[1])
    else:
        print(__doc__ or open(__file__, encoding='utf-8').read().split('import os')[0]); sys.exit(2)


if __name__ == '__main__':
    main(sys.argv[1:])
