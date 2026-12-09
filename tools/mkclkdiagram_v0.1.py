# mkclkdiagram_v0.1.py 版0.1 作成: 2026-12-09 ライセンス: MIT
# クロック系統図 PNG を作る。使い方: python3 -I tools/mkclkdiagram_v0.1.py docs/FM11AD2P_clock_tree_v0.1.png
import sys
from PIL import Image, ImageDraw, ImageFont
F = "/usr/share/fonts/opentype/ipafont-gothic/ipag.ttf"
W, H = 1700, 1000
im = Image.new("RGB", (W, H), "white"); d = ImageDraw.Draw(im)
f = ImageFont.truetype(F, 22); fs = ImageFont.truetype(F, 18); fb = ImageFont.truetype(F, 30)
def box(x, y, w, h, lines, fill="#eef3ff", edge="#335"):
    d.rounded_rectangle([x, y, x+w, y+h], 10, fill=fill, outline=edge, width=2)
    yy = y + 8
    for i, t in enumerate(lines):
        d.text((x+10, yy), t, font=(f if i == 0 else fs), fill="black"); yy += 28 if i == 0 else 24
def arrow(p, q, label=None, col="#222"):
    d.line([p, q], fill=col, width=3)
    import math
    a = math.atan2(q[1]-p[1], q[0]-p[0])
    for s in (0.45, -0.45):
        d.line([q, (q[0]-14*math.cos(a+s), q[1]-14*math.sin(a+s))], fill=col, width=3)
    if label: d.text(((p[0]+q[0])//2+6, (p[1]+q[1])//2-24), label, font=fs, fill=col)
d.text((30, 20), "クロック系統図（ワンボード FM-11 AD2+ / Tang Nano 20K）", font=fb, fill="black")
box(30, 120, 220, 90, ["水晶 27 MHz", "(sys_clk)"], "#fff3d6")
box(330, 70, 330, 130, ["PLL1 (rPLL)", "27 MHz → 54 MHz ×2 出力", "sys54 と sdclk54（位相 180°）"])
box(330, 260, 330, 130, ["PLL2 (rPLL)", "27 MHz → 126 MHz", "(TMDS 直列 FCLK)"])
arrow((250, 150), (330, 135)); arrow((250, 180), (330, 320))
box(330, 440, 330, 90, ["CLKDIV /5", "126 MHz → 25.2 MHz (pclk)"])
arrow((495, 390), (495, 440))
box(740, 60, 330, 100, ["sys54 = 54 MHz", "システム・クロック（全論理）"], "#e2f6e2")
arrow((660, 120), (740, 110))
box(740, 220, 330, 80, ["sdclk54 = 54 MHz (180°)", "→ 内蔵 SDRAM クロック"], "#e2f6e2")
arrow((660, 170), (740, 260))
box(740, 360, 330, 80, ["126 MHz (FCLK)", "OSER10 ×3 → HDMI データ"], "#e2f6e2")
arrow((660, 330), (740, 400))
box(740, 470, 330, 80, ["pclk = 25.2 MHz", "映像 640×480 / OSER10 PCLK"], "#e2f6e2")
arrow((660, 485), (740, 510))
# 54MHz 由来
x0 = 1130
d.text((x0, 20), "sys54 (54 MHz) からの分周・イネーブル", font=f, fill="black")
items = [
 ("メイン CPU（mc6809u 自作）", "イネーブル 1/27 → E = 2.000 MHz"),
 ("サブ CPU（mc6809u 自作）", "イネーブル 1/27 → E = 2.000 MHz"),
 ("DMAC / FDC / PTM 等の I/O", "sys54 同期（E 境界で調停）"),
 ("PTM MC6840", "PTMCLK 19.2 kHz 相当（設計書 №13）"),
 ("キーボード UART", "÷468 → 115.4 kbps (115200)"),
 ("RS232C (i8251)", "÷5624 → 9.6 kbps"),
 ("デバッグ UART", "÷468 → 115.4 kbps、0.31 s 周期"),
 ("SD カード SPI", "初期化 ÷16 = 3.375 MHz / 通常 ÷4 = 13.5 MHz"),
 ("キーボード取り出し周期", "16.67 ms（60 Hz）"),
 ("サブ NMI", "20 ms（1,080,000 クロック）"),
]
yy = 70
for a, b in items:
    box(x0, yy, 530, 70, [a, b], "#fdf0f0"); yy += 82
arrow((1070, 110), (x0, 100)); 
d.text((30, 940), "出典: rtl/tn20k/tn20k_top_v0.7.sv、rtl/top/fm11_main_top_v0.20.v（CE_PERIOD=27, SUB_CE=27, KBD_DIV=468, RS_DIV=5624）、sd_spi.v", font=fs, fill="#444")
im.save(sys.argv[1])
