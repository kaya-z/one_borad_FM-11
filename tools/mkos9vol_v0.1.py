#!/usr/bin/env python3
# mkos9vol_v0.1.py  版: 0.1  作成: 2026-12-15  ライセンス: MIT
# FM-11 の OS-9 の 2HD データ・ディスク（1,021,696 B、FDD_2HD_256）を作り、ファイルをルート・ディレクトリに連続配置で入れる。
#   位置: LSN n = 9,984 + n × 256（トラック 1 面 0 から。トラック 0 は使わない。$E5 で埋める）。
#   LSN 0 は手本のイメージ（既定 build/os92hd00_cpm_v0.3.img）の LSN 0 を写し、ブート・ファイル（DD.BT・DD.BSZ）と名前を変える。
#   調べた根拠: docs/FM11AD2P_cpm_fd1_image_study_v0.1.md §3.1（DD.TOT = 3,952、DD.DIR = 3、DD.SPT = 26）。
# 使い方: mkos9vol_v0.1.py OUT.IMG FILE[=名前] ...   （名前を省くと FILE の基本名。OS-9 の名前は 29 文字まで）
# 環境変数: TEMPLATE（手本のイメージ）、VOLNAME（ボリューム名。既定 "CPM IMAGES"）
import os, sys

IMG = 1021696
LSN0 = 9984
TOT = 3952
DIRSEC = 8           # ルート・ディレクトリの中身のセクタ数（8 × 8 = 64 項目まで）
DATE = bytes([26, 12, 15, 0, 0])    # 2026-12-15 00:00（年は下 2 桁。純正 OS-9 L2 V1.2J は 100 以上を正しく表示しない: dir で 00 になった）


def lsn(n):
    return LSN0 + n * 256


def osname(s, n):
    b = s.encode('ascii')
    if not b or len(b) > n:
        raise SystemExit(f'名前が長い: {s}')
    return b[:-1] + bytes([b[-1] | 0x80])


def seg_fd(att, size, start, count, link=1):
    fd = bytearray(256)
    fd[0] = att
    fd[1:3] = (0).to_bytes(2, 'big')         # FD.OWN
    fd[3:8] = DATE                            # FD.DAT
    fd[8] = link                              # FD.LNK
    fd[9:13] = size.to_bytes(4, 'big')        # FD.SIZ
    fd[13:16] = DATE[:3]                      # FD.Creat
    if count:
        fd[16:19] = start.to_bytes(3, 'big')
        fd[19:21] = count.to_bytes(2, 'big')
    return fd


def main(a):
    if len(a) < 2:
        raise SystemExit('使い方: mkos9vol_v0.1.py OUT.IMG FILE[=名前] ...')
    out = a[0]
    tpl = os.environ.get('TEMPLATE', os.path.join(os.path.dirname(__file__), '..', 'build', 'os92hd00_cpm_v0.3.img'))
    t = open(tpl, 'rb').read()
    if len(t) != IMG:
        raise SystemExit(f'{tpl}: 手本の大きさが違う')
    l0 = bytearray(t[LSN0:LSN0 + 256])
    if int.from_bytes(l0[0:3], 'big') != TOT or l0[3] != 26:
        raise SystemExit(f'{tpl}: 手本の LSN 0 が想定と違う')
    files = []
    for x in a[1:]:
        p, _, n = x.partition('=')
        files.append((n or os.path.basename(p), open(p, 'rb').read()))
    if len(files) + 2 > DIRSEC * 8:
        raise SystemExit('ファイルが多すぎる')
    d = bytearray(b'\xE5' * IMG)
    # 配置: 0 = ID、1-2 = ビットマップ、3 = ルートの FD、4.. = ルートの中身、その後に各ファイルの FD と中身
    nxt = 4 + DIRSEC
    place = []
    for n, b in files:
        cnt = (len(b) + 255) // 256
        place.append((n, b, nxt, cnt))
        nxt += 1 + cnt
    if nxt > TOT:
        raise SystemExit(f'入りきらない（{nxt} > {TOT} セクタ）')
    # LSN 0
    l0[4:6] = ((TOT + 7) // 8).to_bytes(2, 'big')   # DD.MAP
    l0[6:8] = (1).to_bytes(2, 'big')                 # DD.BIT
    l0[8:11] = (3).to_bytes(3, 'big')                # DD.DIR
    l0[11:13] = (0).to_bytes(2, 'big')               # DD.OWN
    l0[13] = 0xFF                                    # DD.ATT
    l0[14:16] = (0x4350).to_bytes(2, 'big')          # DD.DSK（"CP"）
    l0[21:24] = (0).to_bytes(3, 'big')               # DD.BT: ブート・ファイル無し
    l0[24:26] = (0).to_bytes(2, 'big')               # DD.BSZ
    l0[26:31] = DATE                                 # DD.DAT
    l0[31:63] = bytes(32)
    vn = osname(os.environ.get('VOLNAME', 'CPM IMAGES'), 32)
    l0[31:31 + len(vn)] = vn
    d[lsn(0):lsn(1)] = l0
    # ビットマップ（MSB = 小さい LSN。1 = 使用中）
    bm = bytearray((TOT + 7) // 8)
    for s in range(nxt):
        bm[s >> 3] |= 0x80 >> (s & 7)
    d[lsn(1):lsn(1) + 512] = bytes(bm) + bytes(512 - len(bm))
    # ルート
    dirent = bytearray()
    def ent(name, fdl):
        e = bytearray(32); nb = osname(name, 29); e[:len(nb)] = nb; e[29:32] = fdl.to_bytes(3, 'big'); return e
    dirent += ent('..', 3) + ent('.', 3)
    for n, b, s, cnt in place:
        dirent += ent(n, s)
    d[lsn(3):lsn(4)] = seg_fd(0xBF, len(dirent), 4, DIRSEC)
    d[lsn(4):lsn(4 + DIRSEC)] = bytes(dirent) + bytes(DIRSEC * 256 - len(dirent))
    for n, b, s, cnt in place:
        d[lsn(s):lsn(s + 1)] = seg_fd(0x1B, len(b), s + 1, cnt)
        d[lsn(s + 1):lsn(s + 1) + len(b)] = b
        if len(b) % 256:
            d[lsn(s + 1) + len(b):lsn(s + 1 + cnt)] = bytes(256 - len(b) % 256)
    open(out, 'wb').write(d)
    for n, b, s, cnt in place:
        print(f'{n:29s} {len(b):7d} B  FD LSN {s}、中身 LSN {s + 1}-{s + cnt}（イメージ {lsn(s + 1)} B 目から）')
    print(f'{out}: {IMG} B、使用 {nxt} / {TOT} セクタ')


if __name__ == '__main__':
    main(sys.argv[1:])
