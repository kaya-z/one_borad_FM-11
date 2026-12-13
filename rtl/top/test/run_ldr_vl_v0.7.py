# run_ldr_vl_v0.7.py 版: 0.7（v0.6 から: top v0.35 / ldr_regs v0.3 / fdc v0.5 / ローダ v0.4。環境変数 EXPFAST = 期待する fdc_fast_eff（既定 1）。CFG に FDC_FAST=0 を入れて試す）
#!/usr/bin/env python3
# run_ldr_vl_v0.6.py 版: 0.6（v0.5 から: top v0.34（ローダ v0.3 = FAT セクタ・キャッシュ）。SD に 20MB の HD0.IMG を追加し、クラスタを 512B（spc=1）にして、エクステント表の作成が遅くならないことと IPL 到達を確認。）/ 旧 0.5（v0.4 から: ソースを 2026-12-12 の実機版（top v0.33 / sub v0.14 / video v0.5 / z80bd v0.3）に更新、ANK は sdcard/ANK.ROM。FDC_FAST=1 の確認用）  作成: 2026-12-06  改版: 2026-12-13  ライセンス: MIT
# ローダ・モード結合試験: 実 ROM（リポジトリ外 <FM-11>/ROM）と FD イメージから FAT32 の SD イメージを作り、fm11_main_top（LOADER_EN=1）を Verilator で走らせる。
# 必要: 環境変数 TV80CEN = tools/mk_tv80s_cen_v0.1.sh で作った tv80s_cen.v（ext/tv80/rtl/core から生成）
import os as _os; PRJ = _os.path.abspath(_os.path.join(_os.path.dirname(_os.path.abspath(__file__)), '../../..'))
import os, sys, subprocess, tempfile, shutil, importlib.util, random
HERE = os.path.dirname(os.path.abspath(__file__)); ROOT = os.path.dirname(os.path.dirname(os.path.dirname(HERE))); RTL = ROOT + '/rtl'
E = _os.environ['FM11_EXT']; EM = E + '/emulator/Fm11gtk/fpga/rtl'; SCR = os.environ.get('SCR', _os.environ.get('FM11_WORK', '/tmp/fm11work'))
sp = importlib.util.spec_from_file_location('mkfat32', ROOT + '/tools/mkfat32_v0.1.py'); m = importlib.util.module_from_spec(sp); sp.loader.exec_module(m)
rb = lambda n, seed: bytes(random.Random(seed).randrange(256) for _ in range(n))
rd = lambda p: open(p, 'rb').read()
BOOTROM = os.environ.get('BOOTROM', PRJ + '/sdcard/BOOT.ROM')   # 例: RAM 検査ルーチン（$53F0）の先頭を RTS にしたコピー（シミュレーションの時間短縮）
files = [('BOOT    ROM', rd(BOOTROM)), ('SUBSYSE ROM', rd((PRJ + '/sdcard/SUBSYSE.ROM'))), ('SUBSYS  ROM', rd((PRJ + '/sdcard/SUBSYS.ROM'))), ('KANJI   IMG', rb(262144, 5)),
         ('ANK     ROM', rd(PRJ + '/sdcard/ANK.ROM')), ('FD0     IMG', rd(E + '/diskimage/fb2hd00.img')), ('HD0     IMG', bytes(0x13B0000))]
if os.environ.get('CFG'): files.append(('FM11    CFG', os.environ['CFG'].replace('\\n', '\n').encode()))
EXPDIP = os.environ.get('EXPDIP', '0xBF')
tmp = tempfile.mkdtemp(prefix='ldrvl3_', dir=SCR)
try:
    img = tmp + '/sd.img'; open(img, 'wb').write(m.make_image(files, spc=int(os.environ.get('SPC','1'))))
    vl = tmp + '/vl'
    srcs = ['top/fm11_main_top_v0.35.v', 'top/fm11_storage_v0.2.v', 'subcpu/mc6809u_v0.5.v', 'sub/fm11_sub_v0.14.v', 'loader/ldr_regs_v0.3.v', 'blk/blk_svc_v0.3.v', 'fdc/fdc_pos_v0.1.v', 'fdc/fdc_mb8877_v0.5.v', 'dmac/dmac_v0.2.v', 'mdc/fm11_mdc_v0.2.v',
            'io/uart_rx_v0.1.sv', 'io/uart_tx_v0.1.sv', 'io/beep_i2s_v0.1.sv', 'io/dbg_pc_tx_v0.8.sv', 'io/kbd_decode_v0.1.sv', 'io/fm11_kbd_v0.6.sv', 'io/i8251_v0.1.sv', 'sdram/sdram_ctrl_v0.6.sv', 'sdram/sdram_ports_v0.5.sv', 'ptm/ptm6840_v0.2.sv',
            'video/fm11_video_v0.5.sv', 'video/tmds_enc_v0.1.sv', 'video/vid_text_v0.3.sv', 'z80/fm11_cdc_v0.1.sv', 'z80/fm11_z80bd_v0.3.sv']
    r = subprocess.run(['verilator', '--cc', '--exe', '--build', '-j', '8', '-O2', '--public-flat-rw', '-Wno-fatal', '-Wno-lint', '-Wno-style', '--top-module', 'fm11_main_top', '-I' + RTL + '/subcpu', '-I' + ROOT + '/ext/tv80/rtl/core', '-Mdir', vl, '--no-timing',
                    '-GCE_PERIOD=27', '-GCLKS_PER_US=54', '-GSDRAM_INIT=200', '-LDFLAGS', '-lz'] + [RTL + '/' + x for x in srcs] + [os.environ['TV80CEN'], ROOT + '/ext/tv80/rtl/core/tv80_core.v', ROOT + '/ext/tv80/rtl/core/tv80_mcode.v', ROOT + '/ext/tv80/rtl/core/tv80_alu.v', ROOT + '/ext/tv80/rtl/core/tv80_reg.v', HERE + '/../../sd/sd_spi_v0.1.v', HERE + '/tb_ldr_vl_v0.4.cpp'], capture_output=True, text=True)
    if r.returncode: print(r.stdout[-1500:], r.stderr[-1500:]); sys.exit(2)
    args = [vl + '/Vfm11_main_top', '+IMG=' + img, '+FD=' + E + '/diskimage/fb2hd00.img', '+BOOT=' + BOOTROM, '+SUBE=' + (PRJ + '/sdcard/SUBSYSE.ROM'), '+SUB=' + (PRJ + '/sdcard/SUBSYS.ROM'), '+EXPFAST=' + os.environ.get('EXPFAST','1'), '+EXPDIP=' + EXPDIP] + (['+PNG=' + SCR + '/ldr_vid.png'] if os.environ.get('PNG') else [])
    r = subprocess.run(args, cwd=RTL + '/subcpu', capture_output=True, text=True, timeout=3000)
    print(r.stdout[-3500:]); sys.exit(0 if 'LDR BOOT PASS' in r.stdout else 1)
finally:
    shutil.rmtree(tmp, ignore_errors=True)
