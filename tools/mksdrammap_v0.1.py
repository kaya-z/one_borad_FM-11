# mksdrammap_v0.1.py 版0.1 作成: 2026-12-09 ライセンス: MIT
# SDRAM メモリマップ PNG。使い方: python3 -I tools/mksdrammap_v0.1.py docs/FM11AD2P_sdram_map_v0.1.png
import sys
from PIL import Image, ImageDraw, ImageFont
F = "/usr/share/fonts/opentype/ipafont-gothic/ipag.ttf"
W, H = 1500, 1000
im = Image.new("RGB", (W, H), "white"); d = ImageDraw.Draw(im)
f = ImageFont.truetype(F, 22); fs = ImageFont.truetype(F, 17); fb = ImageFont.truetype(F, 30)
d.text((30, 18), "SDRAM メモリマップ（内蔵 64 Mbit = 8 MB、バイト・アドレス）", font=fb, fill="black")
# (開始, 終了, 名前, 色, 説明行, 高さ)
rows = [
 (0x000000, 0x0FFFFF, "メイン RAM 1 MB", "#d6efd6", ["メイン CPU のメモリ（物理 1 MB、$0000-）", "メイン CPU ポート: 0x000000 + m_addr[19:0]", "ローダ宛先 5: 0x000000 + a[17:0]（試験/ローダ書き込み）"], 190),
 (0x100000, 0x100FFF, "サブ ROM1（SUBSYSE）4 KB", "#d6e4f7", ["ローダ宛先 1: 0x100000 + a[11:0]", "サブ CPU（$B000-$BFFF）が rq ポートで読む"], 80),
 (0x101000, 0x103FFF, "（空き）", "#f0f0f0", [], 40),
 (0x104000, 0x107FFF, "サブ ROM2（SUBSYS）16 KB", "#d6e4f7", ["ローダ宛先 2: 0x104000 + a[13:0]", "サブ CPU（$C000-$FFFF）"], 90),
 (0x108000, 0x13FFFF, "（空き）", "#f0f0f0", [], 40),
 (0x140000, 0x17FFFF, "漢字 ROM イメージ 256 KB", "#f7e6c8", ["ローダ宛先 3: 0x140000 + a[17:0]（KANJI.IMG）", "サブ CPU の漢字窓 $AFF4-$AFF7 から読む"], 90),
 (0x180000, 0x1BFFFF, "グラフィック VRAM 256 KB", "#f3d6ee", ["0x180000 + 4×ワード・アドレス（16 ビット）", "1 ワード（32 ビット）= 3 プレーン（下位 24 ビット）", "書き込み: サブ CPU（g ポート）/ 表示: 8 ワード・バースト（v ポート）"], 110),
 (0x1C0000, 0x7FFFFF, "（未使用 約 6.25 MB）", "#f0f0f0", ["将来用"], 60),
]
x, w = 60, 420; y = 90
for a, b, name, col, lines, h in rows:
    d.rectangle([x, y, x+w, y+h], fill=col, outline="#333", width=2)
    d.text((x+10, y+6), name, font=f, fill="black")
    d.text((x+w+10, y-2), "0x%06X" % a, font=fs, fill="#222"); d.text((x+w+10, y+h-20), "0x%06X" % b, font=fs, fill="#222")
    yy = y + 36
    for t in lines:
        d.text((x+w+130, y-2+ (yy-y-34)), "", font=fs); 
    for i, t in enumerate(lines):
        d.text((x+w+140, y+4+i*24), t, font=fs, fill="#222")
    y += h
d.text((30, y+16), "アドレス分解（sdram_ctrl_v0.4）: [22:21] = バンク（4）、[20:10] = 行（2K）、[9:2] = 列（256）、[1:0] = バイト・レーン（DQM）", font=fs, fill="#222")
d.text((30, y+44), "SDRAM: 32 ビット幅、CL=2、BL=1（映像のみ 8 ワード連続読み）、クロック 54 MHz（位相 180°）。ポート調停: メイン / サブ ROM / ローダ / グラフィック / 映像。", font=fs, fill="#222")
d.text((30, y+72), "出典: rtl/sdram/sdram_ports_v0.4.sv、docs/FM11AD2P_sdram_ctrl_design_v0.1.md。スケールは一定でない（空き領域は短縮表示）。", font=fs, fill="#444")
im.save(sys.argv[1])
