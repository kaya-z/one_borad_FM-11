# mkblockdiagram_v0.1.py 版0.1 作成: 2026-12-09 ライセンス: MIT
# モジュール別ブロック図 PNG。使い方: python3 -I tools/mkblockdiagram_v0.1.py docs/FM11AD2P_block_diagram_v0.1.png
import sys, math
from PIL import Image, ImageDraw, ImageFont
F = "/usr/share/fonts/opentype/ipafont-gothic/ipag.ttf"
W, H = 2000, 1270
im = Image.new("RGB", (W, H), "white"); d = ImageDraw.Draw(im)
f = ImageFont.truetype(F, 21); fs = ImageFont.truetype(F, 15); fb = ImageFont.truetype(F, 30)
def box(x, y, w, h, title, lines=(), fill="#eef3ff", edge="#335"):
    h = max(h, 40 + 20*len(lines))
    d.rounded_rectangle([x, y, x+w, y+h], 8, fill=fill, outline=edge, width=2)
    d.text((x+8, y+6), title, font=f, fill="black"); yy = y + 34
    for t in lines: d.text((x+8, yy), t, font=fs, fill="#222"); yy += 20
def group(x, y, w, h, title, col):
    d.rounded_rectangle([x, y, x+w, y+h], 14, outline=col, width=3); d.text((x+12, y-14), " "+title+" ", font=f, fill=col)
def line(p, q, col="#222", both=False, label=None):
    d.line([p, q], fill=col, width=3)
    def head(a, b):
        ang = math.atan2(b[1]-a[1], b[0]-a[0])
        for s in (0.45, -0.45): d.line([b, (b[0]-13*math.cos(ang+s), b[1]-13*math.sin(ang+s))], fill=col, width=3)
    head(p, q)
    if both: head(q, p)
    if label: d.text(((p[0]+q[0])//2+5, (p[1]+q[1])//2-20), label, font=fs, fill=col)
d.text((30, 18), "モジュール別ブロック図（ワンボード FM-11 AD2+ / Tang Nano 20K）", font=fb, fill="black")
# 外部（左）
box(30, 120, 230, 80, "SD カード", ["FAT32: BOOT/SUBSYS/FD0/KANJI…"], "#fff3d6")
box(30, 520, 230, 80, "USB-UART (BL616)", ["pin70 RX → キーボード", "pin69 TX ← デバッグ"], "#fff3d6")
box(30, 700, 230, 60, "RS232C 端子", ["→ i8251（ブロック内）"], "#fff3d6")
box(30, 880, 230, 80, "HDMI コネクタ", ["← 映像 dvi_tx"], "#fff3d6")
box(30, 1040, 230, 70, "LED×6 / S1 / S2", ["S1 = リセット"], "#fff3d6")
# FPGA 枠
group(300, 70, 1670, 1150, "FPGA GW2AR-18C（rtl/tn20k/tn20k_top_v0.7 → fm11_main_top_v0.20）", "#555")
# 記憶系
group(330, 100, 420, 330, "ストレージ（fm11_storage）", "#a60")
box(350, 130, 380, 70, "sd_spi（SPI モード）", ["初期化 3.375 / 通常 13.5 MHz", "↔ SD カード"])
box(350, 225, 380, 80, "blk_svc + 調停", ["512B ブロック ⇔ ファイル(extent)", "クライアント: ローダ / メイン(FDC,MDC)"])
box(350, 330, 380, 80, "ldr_regs（ローダ窓 $E0xx）", ["extent 表・CFG・SD 窓"])
line((260, 160), (350, 165), both=True)
line((540, 200), (540, 225), both=True); line((540, 305), (540, 330), both=True)
# メイン
group(790, 100, 700, 420, "メイン系（E = 2 MHz、sys54 同期）", "#06a")
box(810, 130, 220, 90, "メイン CPU", ["mc6809u（自作）", "E=2.000 MHz"], "#e2f6e2")
box(810, 245, 220, 70, "ブート ROM 4KB", ["BSRAM $5000(AD2+)", "ローダ時 $F000"])
box(810, 335, 220, 70, "共有 RAM / 窓", ["sub と共有（$FC80）"])
box(1060, 130, 200, 70, "FDC MB8877", ["+ fdc_pos（セクタ位置）", "$FD30-$FD37"])
box(1060, 225, 200, 60, "DMAC", ["$FD40-$FD57"])
box(1060, 310, 200, 70, "MDC（HD0）", ["$FDC0-$FDC3 + DMA"])
box(1290, 130, 180, 70, "PTM MC6840", ["$FD38-$FD3F"])
box(1290, 220, 180, 90, "キーボード", ["pin70 → uart_rx", "→ kbd_decode → FIFO", "→ $FD00/$FD01", "→ サブ $AFEC/$AFED"])
box(1290, 345, 180, 70, "i8251 (RS232C)", ["$FD06/$FD07", "pin27 TX / pin28 RX"])
box(810, 440, 660, 60, "I/O デコード・バス調停（E/Q 生成、E 境界で DMA/サブと調停）", ["$FDxx 割り当て、$FD02-$FD05、DIP $FD23、リセット/ローダ・モード切替"], "#f3f3f3")
line((1030, 175), (1060, 175), both=True); line((1160, 200), (1160, 225), both=True); line((1160, 285), (1160, 310), both=True)
line((730, 295), (810, 175), both=True)
# サブ
group(790, 530, 700, 310, "サブ系（fm11_sub、E = 2 MHz）", "#a0a")
box(810, 560, 220, 90, "サブ CPU", ["mc6809u（自作）", "E=2.000 MHz", "サブ ROM $B000-$FFFF"], "#e2f6e2")
box(1060, 560, 190, 90, "テキスト VRAM/属性", ["80×25 + 属性", "CRTC レジスタ", "→ 映像 vid_text"])
box(1280, 560, 190, 90, "漢字/ANK 窓", ["$AFF4-$AFF7", "KANJI.IMG は SDRAM"])
box(810, 690, 660, 70, "サブ I/O（$AFxx）", ["キー $AFE4/$AFEC/$AFED、ブザー、$FD04/$FD05 連携、NMI 20 ms"], "#f3f3f3")
line((920, 500), (920, 560), both=True)
# 映像
group(790, 870, 700, 150, "映像（fm11_video、pclk 25.2 MHz）", "#080")
box(810, 900, 300, 90, "vid_text", ["サブ VRAM/CRTC を表示", "パレット・属性"])
box(1140, 900, 330, 90, "dvi_tx（tmds_enc ×3）", ["OSER10 ×3 + TLVDS_OBUF", "→ HDMI コネクタ"])
line((1110, 945), (1140, 945)); 
# SDRAM
group(330, 460, 420, 540, "SDRAM（内蔵 64Mbit、54 MHz）", "#c00")
box(350, 490, 380, 90, "sdram_ports", ["ポート調停: メイン/サブ ROM/", "漢字/映像/ローダ → 1 ポート", "アドレス割り当て"])
box(350, 610, 380, 90, "sdram_ctrl（自作 BL=8）", ["初期化/リフレッシュ/", "バースト（映像）"])
box(350, 730, 380, 90, "SDRAM チップ（内蔵）", ["メイン RAM 1MB（$0000-）", "SUBSYS(+SUBSYSE) / KANJI"], "#fbe9e9")
line((540, 580), (540, 610), both=True); line((540, 700), (540, 730), both=True)
line((810, 470), (730, 535), both=True)
# デバッグ
box(350, 1040, 380, 90, "dbg_pc_tx / uart_tx", ["PC 範囲・FDC・キー(K/Q/B)", "0.31 s 周期 115200 8N1 → pin69"], "#f6f0ff")
box(790, 1050, 700, 100, "クロック/リセット（PLL1 54 MHz×2、PLL2 126 MHz → pclk 25.2 MHz）", ["LED0=PLL1 LED1=PLL2 LED2=SDRAM LED3=ローダ完了 LED4/5=ローダ状態 または 未実装命令"], "#fffbe0")
# 外部との接続
d.text((30, 1235), "凡例: 緑=CPU 青=メイン周辺 紫=サブ 赤=SDRAM 茶=ストレージ。出典 rtl/top/fm11_main_top_v0.20.v、rtl/top/fm11_storage_v0.1.v、rtl/sub/fm11_sub_v0.8.v、rtl/video/fm11_video_v0.2.sv", font=fs, fill="#444")
im.save(sys.argv[1])
