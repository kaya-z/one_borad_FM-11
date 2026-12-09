#!/usr/bin/env python3
# run_rtl_test_v0.1.py  版: 0.1  作成: 2026-12-06  ライセンス: MIT
# ローダ ROM を C++ ハーネスで走らせて I/O ログを取り、ldr_regs(RTL, iverilog)へ再生して結果を比較する。
import os, sys, random, subprocess, tempfile, shutil, importlib.util
HERE = os.path.dirname(os.path.abspath(__file__)); ROOT = os.path.dirname(os.path.dirname(os.path.dirname(HERE)))
sp = importlib.util.spec_from_file_location('mkfat32', os.path.join(ROOT, 'tools', 'mkfat32_v0.1.py'))
m = importlib.util.module_from_spec(sp); sp.loader.exec_module(m)
rnd = random.Random(7); rb = lambda n: bytes(rnd.randrange(256) for _ in range(n))
ROM = os.path.join(ROOT, 'loader', 'loader_v0.1.rom'); TB = os.path.join(ROOT, 'loader', 'test', 'loader_tb')
def case(name, files, cfg=None, frag=None, mbr=False, spc=4):
    tmp = tempfile.mkdtemp(prefix='rtl_', dir='/tmp'); ok = True
    try:
        fl = list(files) + ([('FM11    CFG', cfg)] if cfg else [])
        img = tmp + '/sd.img'; open(img, 'wb').write(m.make_image(fl, spc=spc, mbr=mbr, frag=frag))
        env = dict(os.environ, LDR_LOG=tmp + '/io.log')
        subprocess.run([TB, ROM, img, tmp], env=env, check=True)
        vvp = tmp + '/t.vvp'
        subprocess.run(['iverilog', '-g2012', '-o', vvp, HERE + '/tb_ldr_v0.1.v', HERE + '/../ldr_regs_v0.1.v'], check=True)
        r = subprocess.run(['vvp', vvp, f'+IMG={img}', f'+LOG={tmp}/io.log', f'+OUT={tmp}'], capture_output=True, text=True)
        print(f'[{name}]', r.stdout.strip().splitlines()[-3:])
        if 'mismatches=0' not in r.stdout: ok = False
        for i in range(6):
            a = open(f'{tmp}/win{i}.bin', 'rb').read(); b = open(f'{tmp}/rtl_win{i}.bin', 'rb').read()
            if a != b: print(f'  window {i} differs'); ok = False
        if open(tmp + '/ext.txt').read() != open(tmp + '/rtl_ext.txt').read(): print('  extents differ'); ok = False
        print('  ' + ('OK' if ok else 'FAIL'))
    finally:
        shutil.rmtree(tmp, ignore_errors=True)
    return ok
base = [('BOOT    ROM', rb(4096)), ('SUBSYSE ROM', rb(4096)), ('SUBSYS  ROM', rb(16384)), ('KANJI   IMG', rb(262144))]
res = [case('basic', base),
       case('drives+cfg', base + [('FD0     IMG', rb(1021696))], cfg=b'DIP=$A5\nBAUD_RS=96\n', mbr=True)]
sys.exit(0 if all(res) else 1)
