#!/usr/bin/env python3
# run_ldr_vl_v0.4.py 版: 0.4（AD2+ ROM、top v0.18）  作成: 2026-12-06  ライセンス: MIT
# ローダ・モード結合試験: 実 ROM（リポジトリ外 /export/nas/archives/FM-11/ROM）と FD イメージから FAT32 の SD イメージを作り、fm11_main_top（LOADER_EN=1）を Verilator で走らせる。
import os, sys, subprocess, tempfile, shutil, importlib.util, random
HERE = os.path.dirname(os.path.abspath(__file__)); ROOT = os.path.dirname(os.path.dirname(os.path.dirname(HERE))); RTL = ROOT + '/rtl'
E = '/export/nas/archives/FM-11'; EM = E + '/emulator/Fm11gtk/fpga/rtl'; SCR = os.environ.get('SCR', '/tmp/claude-1000/s/850502319243/scratchpad')
sp = importlib.util.spec_from_file_location('mkfat32', ROOT + '/tools/mkfat32_v0.1.py'); m = importlib.util.module_from_spec(sp); sp.loader.exec_module(m)
rb = lambda n, seed: bytes(random.Random(seed).randrange(256) for _ in range(n))
rd = lambda p: open(p, 'rb').read()
files = [('BOOT    ROM', rd('/export/nas/archives/FM-11/one_borad_FM-11/sdcard/BOOT.ROM')), ('SUBSYSE ROM', rd('/export/nas/archives/FM-11/one_borad_FM-11/sdcard/SUBSYSE.ROM')), ('SUBSYS  ROM', rd('/export/nas/archives/FM-11/one_borad_FM-11/sdcard/SUBSYS.ROM')), ('KANJI   IMG', rb(262144, 5)),
         ('ANK     ROM', rd(SCR + '/ank.bin')), ('FD0     IMG', rd(E + '/diskimage/fb2hd00.img'))]
if os.environ.get('CFG'): files.append(('FM11    CFG', os.environ['CFG'].replace('\\n', '\n').encode()))
EXPDIP = os.environ.get('EXPDIP', '0xBF')
tmp = tempfile.mkdtemp(prefix='ldrvl3_', dir=SCR)
try:
    img = tmp + '/sd.img'; open(img, 'wb').write(m.make_image(files, spc=64))
    vl = tmp + '/vl'
    srcs = ['top/fm11_main_top_v0.18.v', 'top/fm11_storage_v0.1.v', 'subcpu/mc6809u_v0.3.v', 'sub/fm11_sub_v0.8.v', 'loader/ldr_regs_v0.2.v', 'blk/blk_svc_v0.1.v', 'fdc/fdc_pos_v0.1.v', 'fdc/fdc_mb8877_v0.2.v', 'dmac/dmac_v0.1.v', 'mdc/fm11_mdc_v0.2.v',
            'io/uart_rx_v0.1.sv', 'io/uart_tx_v0.1.sv', 'io/fm11_kbd_v0.2.sv', 'io/i8251_v0.1.sv', 'sdram/sdram_ctrl_v0.4.sv', 'sdram/sdram_ports_v0.4.sv', 'ptm/ptm6840_v0.2.sv', 'video/fm11_video_v0.2.sv', 'video/tmds_enc_v0.1.sv', 'video/vid_text_v0.3.sv']
    r = subprocess.run(['verilator', '--cc', '--exe', '--build', '-j', '8', '-O2', '--public-flat-rw', '-Wno-fatal', '-Wno-lint', '-Wno-style', '--top-module', 'fm11_main_top', '-I' + RTL + '/subcpu', '-Mdir', vl, '--no-timing',
                    '-GCE_PERIOD=27', '-GCLKS_PER_US=54', '-GFDC_FAST=1', '-GSDRAM_INIT=200', '-LDFLAGS', '-lz'] + [RTL + '/' + x for x in srcs] + [HERE + '/../../sd/sd_spi_v0.1.v', HERE + '/tb_ldr_vl_v0.3.cpp'], capture_output=True, text=True)
    if r.returncode: print(r.stdout[-1500:], r.stderr[-1500:]); sys.exit(2)
    args = [vl + '/Vfm11_main_top', '+IMG=' + img, '+FD=' + E + '/diskimage/fb2hd00.img', '+BOOT=' + '/export/nas/archives/FM-11/one_borad_FM-11/sdcard/BOOT.ROM', '+SUBE=' + '/export/nas/archives/FM-11/one_borad_FM-11/sdcard/SUBSYSE.ROM', '+SUB=' + '/export/nas/archives/FM-11/one_borad_FM-11/sdcard/SUBSYS.ROM', '+EXPDIP=' + EXPDIP] + (['+PNG=' + SCR + '/ldr_vid.png'] if os.environ.get('PNG') else [])
    r = subprocess.run(args, cwd=RTL + '/subcpu', capture_output=True, text=True, timeout=3000)
    print(r.stdout[-3500:]); sys.exit(0 if 'LDR BOOT PASS' in r.stdout else 1)
finally:
    shutil.rmtree(tmp, ignore_errors=True)
