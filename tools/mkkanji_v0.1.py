#!/usr/bin/env python3
# mkkanji_v0.1.py  版: 0.1  作成: 2026-12-06
# 目的: FM-11 漢字ボード用の漢字イメージ(256KB = 第一水準128KB + 第二水準128KB)を、東雲16ドットフォント(BDF)から作る。
#       設計: docs/FM11AD2P_kanji_board_design_v0.1.md §1.1(JIS→グリフ番号 G の閉じた式)、§3(生成モード A/B)。
# 使い方:
#   mkkanji_v0.1.py --font kanji-16.bit --out kanji_img_v0.1.bin                 # モード B: 全て東雲
#   mkkanji_v0.1.py --font kanji-16.bit --rom kanji.rom --out ...                # モード A: 第一水準=実機ROM、第二水準=東雲
#   mkkanji_v0.1.py --font kanji-16.bit --rom kanji.rom --check                  # 照合のみ(出力なし): 東雲と実機ROMの字形の一致度
# 実機の kanji.rom は著作権物なので、リポジトリに含めない(.gitignore 済み)。東雲は Public Domain(AUTHORS/LICENSE を原本のまま同梱すること)。
# イメージの配置: ROM上のバイト位置 = (G & 0xFFF)*32 + 行*2 (+1 = 右半分)。G<0x1000 は第一水準(前半128KB)、G>=0x1000 は第二水準(後半128KB)。
import argparse, sys, zlib

# サブROM($E831)を参照コアで実行して確定した式(8,836コード中 7,050 コードで全一致)。
# G = BASE[hi>>4][lo>>5] + ((hi&0x0F)<<5) + (lo&0x1F)
BASE = {
    2: {1: 0x000, 2: 0x200, 3: 0x100},
    3: {1: 0x400, 2: 0x600, 3: 0x800},
    4: {1: 0xA00, 2: 0xC00, 3: 0xE00},
    5: {1: 0x1000, 2: 0x1200, 3: 0x1400},
    6: {1: 0x1600, 2: 0x1800, 3: 0x1A00},
    7: {1: 0x1C00, 2: 0x1E00, 3: 0x1D00},
}
L1_ROWS = list(range(0x21, 0x28)) + list(range(0x30, 0x50))   # 区 0x21-0x27, 0x30-0x4F (3,666 コード)
L2_ROWS = list(range(0x50, 0x74))                             # 区 0x50-0x73 (3,384 コード)


def jis_to_g(hi, lo):
    return BASE[hi >> 4][lo >> 5] + ((hi & 0x0F) << 5) + (lo & 0x1F)


def read_bdf(path):
    """東雲 BDF(ビットマップは '.' と '#'/'@' などのアスキーアート形式)を読み、{JISコード: 32バイト} を返す。"""
    glyphs = {}
    code = None
    rows = None
    with open(path, encoding='latin1') as f:
        for line in f:
            line = line.rstrip('\r\n')
            if line.startswith('ENCODING'):
                code = int(line.split()[1])
            elif line.startswith('BITMAP'):
                rows = []
            elif line.startswith('ENDCHAR'):
                if code is not None and rows is not None and len(rows) == 16:
                    b = bytearray()
                    for r in rows:
                        v = 0
                        for ch in r[:16].ljust(16, '.'):
                            v = (v << 1) | (0 if ch == '.' else 1)
                        b += bytes([v >> 8, v & 0xFF])          # 左8ドット、右8ドット(MSB が左端)
                    glyphs[code] = bytes(b)
                code = rows = None
            elif rows is not None:
                rows.append(line)
    return glyphs


def hamming(a, b):
    return sum(bin(x ^ y).count('1') for x, y in zip(a, b))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--font', required=True, help='東雲 kanji-16.bit (BDF)')
    ap.add_argument('--rom', help='実機 kanji.rom (128KB)。指定するとモード A')
    ap.add_argument('--out', help='出力 (256KB)')
    ap.add_argument('--check', action='store_true', help='東雲と実機ROMの字形を比較して報告のみ')
    a = ap.parse_args()

    glyphs = read_bdf(a.font)
    print('font: %d glyphs' % len(glyphs), file=sys.stderr)

    rom = None
    if a.rom:
        rom = open(a.rom, 'rb').read()
        if len(rom) != 0x20000:
            sys.exit('kanji.rom must be 131072 bytes')

    if a.check:
        if rom is None:
            sys.exit('--check needs --rom')
        # G が正しければ、東雲の字形に最も近い実機ROMのグリフ(4096個の全探索)は、式で求めた G の位置にあるはず。
        # 字体が違うので完全一致はしない。標本(9コードに1つ)の「最近傍が G と一致した割合」を、偶然の水準(1/4096)と比べ、5%超なら一致とみなす。
        # 実機ROMの字形は東雲より左へ1ドット寄っていることがある(目視で確認)ので、東雲側を -1/0/+1 ドット動かした最小距離を使う。
        def rowshift(b, k):
            o = bytearray()
            for i in range(16):
                v = (b[i * 2] << 8) | b[i * 2 + 1]
                v = ((v << k) if k >= 0 else (v >> -k)) & 0xFFFF
                o += bytes([v >> 8, v & 0xFF])
            return int.from_bytes(bytes(o), 'big')
        ints = [int.from_bytes(rom[i * 32:i * 32 + 32], 'big') for i in range(4096)]
        codes = [(hi << 8) | lo for hi in L1_ROWS for lo in range(0x21, 0x7F)]
        hit = tot = 0; dsum = 0
        for c in codes[::9]:
            if c not in glyphs:
                continue
            g = jis_to_g(c >> 8, c & 0xFF)
            xs = [rowshift(glyphs[c], k) for k in (-1, 0, 1)]
            d = [min(bin(x ^ y).count('1') for x in xs) for y in ints]
            best = d.index(min(d))
            tot += 1; hit += (best == g); dsum += d[g]
        print('L1: %d sampled glyphs; nearest ROM glyph == computed G for %d (%.0f%%); mean distance at G %.1f of 256 bits' % (tot, hit, 100.0 * hit / tot, dsum / tot))
        print('(chance level = 1/4096; the fonts differ in style, so a perfect match is not expected)')
        print('=> G mapping %s' % ('consistent' if hit * 20 > tot else 'SUSPECT'))
        return

    if not a.out:
        sys.exit('--out is required')
    img = bytearray(0x40000)            # 256KB: 未割り当てと未収録は 0
    n1 = n2 = miss = 0
    for rows, lvl in ((L1_ROWS, 1), (L2_ROWS, 2)):
        for hi in rows:
            for lo in range(0x21, 0x7F):
                c = (hi << 8) | lo
                g = jis_to_g(hi, lo)
                off = (g & 0xFFF) * 32 + (0x20000 if g >= 0x1000 else 0)
                if lvl == 1 and rom is not None:
                    img[off:off + 32] = rom[off:off + 32]
                    n1 += 1
                elif c in glyphs:
                    img[off:off + 32] = glyphs[c]
                    if lvl == 1: n1 += 1
                    else: n2 += 1
                else:
                    miss += 1
    open(a.out, 'wb').write(img)
    mode = 'A (L1 = real ROM, L2 = Shinonome)' if rom is not None else 'B (all Shinonome)'
    print('mode %s: L1 %d glyphs, L2 %d glyphs, %d codes without a glyph' % (mode, n1, n2, miss))
    print('wrote %s  size=%d  crc32=%08x' % (a.out, len(img), zlib.crc32(bytes(img)) & 0xFFFFFFFF))


if __name__ == '__main__':
    main()
