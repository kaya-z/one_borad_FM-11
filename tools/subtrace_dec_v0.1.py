#!/usr/bin/env python3
# subtrace_dec_v0.1.py  版: 0.1  作成: 2026-12-11  ライセンス: MIT
# sub バス追跡ダンプ（デバッグ UART の "[TR]"〜"[/TR]"）を読める形にする。設計: docs/FM11AD2P_subtrace_design_v0.1.md
# 使い方: subtrace_dec_v0.1.py <ログ> [-n 件数]   ログは uart_log や試験台の出力。最後の [TR] ブロックを読む。-n は末尾から表示する件数（既定 128 = 全部）。
# 1 件 = 32 ビット {rw, vma, pf, trig, gap[3:0], addr[15:0], data[7:0]}。ダンプは古い順。
import re, sys
def region(a):
    if a < 0x8000: return 'VRAM'
    if a < 0x9000: return 'CVRAM'
    if a < 0x9F80: return 'RAM'
    if a < 0xA000: return 'SHR'
    if a < 0xB000: return 'RAM' if a < 0xAF00 else 'IO'
    if a < 0xD000: return 'ROM2'
    return 'ROM1'
def main():
    args = sys.argv[1:]; n = 128
    if '-n' in args: i = args.index('-n'); n = int(args[i + 1]); del args[i:i + 2]
    txt = open(args[0], 'rb').read().decode('latin1')
    i = txt.rfind('[TR]'); j = txt.find('[/TR]', i)
    if i < 0 or j < 0: print('NO [TR] block'); return 1
    ents = []
    for line in txt[i + 4:j].split('\n'):
        t = re.findall(r'(?<![0-9A-Fa-f.])[0-9A-F]{8}(?![0-9A-Fa-f.])', line)
        if len(t) == 8: ents += [int(x, 16) for x in t]
    print(f'{len(ents)} 件（古い順）')
    base = len(ents) - min(n, len(ents))
    for k in range(base, len(ents)):
        e = ents[k]; rw = e >> 31; vma = e >> 30 & 1; pf = e >> 29 & 1; tg = e >> 28 & 1; gap = e >> 24 & 15; a = e >> 8 & 0xFFFF; d = e & 0xFF
        print(f'{k:3d} {"R" if rw else "W"}{"" if vma else "(!vma)"} {a:04X} {d:02X} {region(a):5s} gap={gap:2d}{" pf" if pf else "   "}{"  <== PC<$8000 を検出" if tg else ""}')
    return 0
sys.exit(main())
