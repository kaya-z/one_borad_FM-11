#!/usr/bin/env python3
# run_sys_blk_v0.1.py  版: 0.1  作成: 2026-12-06  ライセンス: MIT
# 結合試験: FAT32 イメージ(必須 ROM + HD0.IMG[断片化])を作り、ローダ(C++ ハーネス)で決まるエクステントを取り、
# fm11_mdc + fm11_storage(ローダ窓/blk_svc/sd_spi) + SD カード・モデルで HD の読み書きを検証する（rtl/top/test/tb_sys_blk_v0.1.v）。
import os as _os
import os, sys, random, subprocess, tempfile, shutil, importlib.util
HERE = os.path.dirname(os.path.abspath(__file__)); ROOT = os.path.dirname(os.path.dirname(os.path.dirname(HERE)))
sp = importlib.util.spec_from_file_location('mkfat32', os.path.join(ROOT, 'tools', 'mkfat32_v0.1.py'))
m = importlib.util.module_from_spec(sp); sp.loader.exec_module(m)
EM = (_os.environ['FM11_EXT'] + '/emulator/Fm11gtk/fpga')
rnd = random.Random(3); rb = lambda n: bytes(rnd.randrange(256) for _ in range(n))
def fpat(s): return bytes(((s * 7 + i * 3 + (s >> 8)) & 255) for i in range(256))
hd = b''.join(fpat(s) for s in range(80640))
files = [('BOOT    ROM', rb(4096)), ('SUBSYSE ROM', rb(4096)), ('SUBSYS  ROM', rb(16384)), ('KANJI   IMG', rb(262144)), ('HD0     IMG', hd)]
cache = os.environ.get('SYSBLK_CACHE')   # 指定すると画像と ext.txt を再利用（デバッグ用）
tmp = cache if cache else tempfile.mkdtemp(prefix='sysblk_', dir='/tmp')
os.makedirs(tmp, exist_ok=True)
try:
    img = tmp + '/sd.img'
    if not os.path.exists(tmp + '/ext.txt'):
        open(img, 'wb').write(m.make_image(files, spc=64, frag={'HD0     IMG': 100}))
        subprocess.run([os.path.join(ROOT, 'loader/test/loader_tb'), os.path.join(ROOT, 'loader/loader_v0.1.rom'), img, tmp], check=True)
    regs = open(tmp + '/regs.txt').read(); print(regs.splitlines()[0], regs.splitlines()[2])
    print('extents(HD):', [l for l in open(tmp + '/ext.txt') if l.startswith('2 ')])
    vvp = tmp + '/t.vvp'
    subprocess.run(['iverilog', '-g2012', '-o', vvp, HERE + '/tb_sys_blk_v0.1.v', HERE + '/../fm11_storage_v0.1.v', HERE + '/../../loader/ldr_regs_v0.1.v',
                    HERE + '/../../blk/blk_svc_v0.1.v', HERE + '/../../mdc/fm11_mdc_v0.2.v', HERE + '/../../sd/sd_spi_v0.1.v'], check=True)
    r = subprocess.run(['vvp', vvp, f'+IMG={img}', f'+EXT={tmp}/ext.txt'], capture_output=True, text=True)
    print(r.stdout[-1500:]); sys.exit(0 if 'PASS' in r.stdout else 1)
finally:
    if not cache: shutil.rmtree(tmp, ignore_errors=True)
