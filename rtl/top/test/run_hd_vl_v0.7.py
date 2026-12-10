#!/usr/bin/env python3
# run_hd_vl_v0.5.py  版: 0.6（top v0.13 / sub v0.5 / sdram v0.3 / video v0.2 に更新）  作成: 2026-12-06  ライセンス: MIT
# MDC(HD0) 試験（Verilator）。FAT32 イメージ（HD0 断片化）を作り、ローダ(C++ ハーネス)でエクステントを得て、
# hdtest_v0.1.asm を as09 でアセンブルし、Verilator 版 fm11_main_top で CPU → MDC → DMAC ch2 → blk_svc → SD の経路を検証する。
import os as _os
import os, sys, subprocess, tempfile, shutil, importlib.util
HERE = os.path.dirname(os.path.abspath(__file__)); ROOT = os.path.dirname(os.path.dirname(os.path.dirname(HERE)))
sp = importlib.util.spec_from_file_location('mkfat32', os.path.join(ROOT, 'tools', 'mkfat32_v0.1.py'))
m = importlib.util.module_from_spec(sp); sp.loader.exec_module(m)
EM = (_os.environ['FM11_EXT'] + '/emulator/Fm11gtk/fpga/rtl')
def fpat(s): return bytes(((s * 7 + i * 3 + (s >> 8)) & 255) for i in range(256))
import random; rnd = random.Random(3); rb = lambda n: bytes(rnd.randrange(256) for _ in range(n))
hd = b''.join(fpat(s) for s in range(80640))
files = [('BOOT    ROM', rb(4096)), ('SUBSYSE ROM', rb(4096)), ('SUBSYS  ROM', rb(16384)), ('KANJI   IMG', rb(262144)), ('HD0     IMG', hd)]
tmp = tempfile.mkdtemp(prefix='hdvl_', dir='/tmp')
try:
    img = tmp + '/sd.img'
    open(img, 'wb').write(m.make_image(files, spc=64, frag={'HD0     IMG': 100}))
    subprocess.run([os.path.join(ROOT, 'loader/test/loader_tb'), os.path.join(ROOT, 'loader/loader_v0.1.rom'), img, tmp], check=True, stdout=subprocess.DEVNULL)
    subprocess.run([sys.executable, os.path.join(ROOT, 'tools/as09_v0.1.py'), HERE + '/hdtest_v0.1.asm', '-o', tmp + '/hdtest.bin', '--base', '0x5000', '--size', '4096', '--fill', '0xFF'], check=True, stdout=subprocess.DEVNULL)
    vl = tmp + '/vl'
    srcs = ['top/fm11_main_top_v0.15.v', 'top/fm11_storage_v0.1.v', 'subcpu/mc6809u_v0.3.v', 'sub/fm11_sub_v0.7.v', 'loader/ldr_regs_v0.1.v', 'blk/blk_svc_v0.1.v', 'fdc/fdc_pos_v0.1.v',
            'fdc/fdc_mb8877_v0.1.v', 'dmac/dmac_v0.1.v', 'mdc/fm11_mdc_v0.2.v', 'io/uart_rx_v0.1.sv', 'io/uart_tx_v0.1.sv', 'io/fm11_kbd_v0.1.sv', 'io/i8251_v0.1.sv', 'sdram/sdram_ctrl_v0.4.sv', 'sdram/sdram_ports_v0.4.sv', 'ptm/ptm6840_v0.2.sv', 'video/fm11_video_v0.2.sv', 'video/tmds_enc_v0.1.sv', 'video/vid_text_v0.3.sv']
    rtl = os.path.join(ROOT, 'rtl')
    subprocess.run(['verilator', '--cc', '--exe', '--build', '-j', '8', '-O2', '--public-flat-rw', '-Wno-fatal', '-Wno-lint', '-Wno-style', '--top-module', 'fm11_main_top',
                    '-I' + rtl + '/subcpu', '-Mdir', vl, '--no-timing', '-GCE_PERIOD=27', '-GCLKS_PER_US=54', '-GFDC_FAST=1', '-GSDRAM_INIT=200', '-GLOADER_EN=0'] + [os.path.join(rtl, x) for x in srcs] +
                   [HERE + '/../../sd/sd_spi_v0.1.v', HERE + '/tb_hd_vl_v0.4.cpp'], check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    r = subprocess.run([vl + '/Vfm11_main_top', '+ROM=' + tmp + '/hdtest.bin', '+IMG=' + img, '+EXT=' + tmp + '/ext.txt'], cwd=rtl + '/subcpu', capture_output=True, text=True, timeout=1500)
    print(r.stdout[-1500:]); sys.exit(0 if 'HD PASS' in r.stdout else 1)
finally:
    shutil.rmtree(tmp, ignore_errors=True)
