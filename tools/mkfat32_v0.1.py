#!/usr/bin/env python3
# mkfat32_v0.1.py  版: 0.1  作成: 2026-12-06  ライセンス: MIT
# ローダ試験用の FAT32 イメージ生成。ルート・ディレクトリにファイルを置く（LFN 項目と削除項目を混ぜる）。
# API: make_image(files, spc=4, mbr=False, frag=None, fatsectors_margin=...) -> bytes
#   files: [(name83, bytes)]  name83 は 11 文字（例 "BOOT    ROM"）
#   frag : {name83: chunk}  そのファイルは chunk クラスタごとに 1 クラスタの隙間（ダミー）を挟んで確保
import struct, math

def make_image(files, spc=4, mbr=False, frag=None, reserved=32, nfat=2):
    frag = frag or {}
    bs = 512
    csz = spc * bs
    need = 1  # ルート・ディレクトリ 1 クラスタ
    for n, d in files:
        c = max(1, math.ceil(len(d) / csz))
        need += c
        if n in frag:
            need += c // frag[n] + 1
    ncl = need + 16
    fatsz = math.ceil((ncl + 2) * 4 / bs)
    part_start = 2048 if mbr else 0
    data_start_rel = reserved + nfat * fatsz
    total = data_start_rel + ncl * spc
    img = bytearray((part_start + total) * bs)
    # BPB
    b = bytearray(bs)
    b[0:3] = b'\xEB\x58\x90'; b[3:11] = b'MSWIN4.1'
    struct.pack_into('<HBHBHHBHHHII', b, 11, bs, spc, reserved, nfat, 0, 0, 0xF8, 0, 63, 255, part_start, total)
    struct.pack_into('<IHHIHH', b, 36, fatsz, 0, 0, 2, 1, 6)
    b[66] = 0x29; b[71:82] = b'NO NAME    '; b[82:90] = b'FAT32   '
    b[510:512] = b'\x55\xAA'
    base = part_start * bs
    img[base:base + bs] = b
    fat = [0] * (ncl + 2)
    fat[0] = 0x0FFFFFF8; fat[1] = 0x0FFFFFFF
    nxt = [2]
    def alloc_one():
        c = nxt[0]; nxt[0] += 1; return c
    root = alloc_one(); fat[root] = 0x0FFFFFFF
    def cl_off(c):
        return (part_start + data_start_rel + (c - 2) * spc) * bs
    entries = []
    # LFN 項目と削除項目（読み飛ばし確認用）
    e = bytearray(32); e[0] = 0x41; e[11] = 0x0F; entries.append(e)
    e = bytearray(32); e[0:11] = b'\xE5ELETED TXT'; e[11] = 0x20; entries.append(e)
    for name, d in files:
        n = max(1, math.ceil(len(d) / csz)) if len(d) else 0
        chain = []
        chunk = frag.get(name)
        while len(chain) < n:
            chain.append(alloc_one())
            if chunk and len(chain) % chunk == 0 and len(chain) < n:
                g = alloc_one(); fat[g] = 0x0FFFFFFF   # 隙間
        for i, c in enumerate(chain):
            fat[c] = chain[i + 1] if i + 1 < len(chain) else 0x0FFFFFFF
            seg = d[i * csz:(i + 1) * csz]
            o = cl_off(c); img[o:o + len(seg)] = seg
        e = bytearray(32); e[0:11] = name.encode('ascii'); e[11] = 0x20
        first = chain[0] if chain else 0
        struct.pack_into('<H', e, 20, first >> 16); struct.pack_into('<H', e, 26, first & 0xFFFF)
        struct.pack_into('<I', e, 28, len(d)); entries.append(e)
    o = cl_off(root)
    for i, e in enumerate(entries):
        img[o + 32 * i:o + 32 * i + 32] = e
    fb = b''.join(struct.pack('<I', v) for v in fat).ljust(fatsz * bs, b'\0')
    for k in range(nfat):
        o = (part_start + reserved + k * fatsz) * bs
        img[o:o + len(fb)] = fb
    if mbr:
        m = bytearray(bs)
        m[446 + 4] = 0x0C
        struct.pack_into('<II', m, 446 + 8, part_start, total)
        m[510:512] = b'\x55\xAA'
        img[0:bs] = m
    return bytes(img)

if __name__ == '__main__':
    import sys
    open(sys.argv[1], 'wb').write(make_image([('TEST    BIN', bytes(range(256)) * 20)]))
