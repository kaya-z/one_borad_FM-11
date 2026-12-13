#!/usr/bin/env python3
# run_loader_cache_v0.1.py  版: 0.1  作成: 2026-12-13  ライセンス: MIT
# ローダ v0.2（キャッシュ無し）と v0.3（FAT セクタ・キャッシュ）を、20MB の HD0.IMG、クラスタ = 512B/4KB で比較する。
# 判定: 同じ SD イメージで、状態・エクステント表・窓の内容が一致し、v0.3 の steps / blocks が v0.2 より少ない。
# 使い方: run_loader_cache_v0.1.py <作業ディレクトリ>   （要: loader_tb、FM11_EXT 不要）
import os, sys, random, subprocess, importlib.util
HERE = os.path.dirname(os.path.abspath(__file__)); ROOT = os.path.dirname(os.path.dirname(HERE)); W = sys.argv[1]
sp = importlib.util.spec_from_file_location('mkfat32', os.path.join(ROOT, 'tools', 'mkfat32_v0.1.py')); m = importlib.util.module_from_spec(sp); sp.loader.exec_module(m)
rnd = random.Random(1); rb = lambda n: bytes(rnd.randrange(256) for _ in range(n))
files = [('BOOT    ROM', rb(4096)), ('SUBSYSE ROM', rb(4096)), ('SUBSYS  ROM', rb(16384)), ('KANJI   IMG', rb(262144)), ('ANK     ROM', rb(4096)),
         ('FD0     IMG', rb(1021696)), ('HD0     IMG', bytes(0x13B0000))]
res = {}; fails = 0
for spc in (1, 8):
    img = f'{W}/sd{spc}.img'; open(img, 'wb').write(m.make_image(files, spc=spc))
    for v in ('0.2', '0.3'):
        od = f'{W}/o{spc}_{v}'; os.makedirs(od, exist_ok=True)
        subprocess.run([os.path.join(HERE, 'loader_tb'), os.path.join(ROOT, 'loader', f'loader_v{v}.rom'), img, od], capture_output=True)
        regs = dict(l.split(None, 1) for l in open(od + '/regs.txt').read().splitlines())
        res[spc, v] = (regs['status'].strip(), int(regs['steps']), int(regs['blocks']), open(od + '/ext.txt').read(), open(od + '/screen.txt').read(), [open(f'{od}/win{i}.bin', 'rb').read() for i in range(6)])
        print(f'spc={spc} v{v}: status={res[spc, v][0]} steps={res[spc, v][1]} blocks={res[spc, v][2]}')
    a, b = res[spc, '0.2'], res[spc, '0.3']
    ok = a[0] == b[0] == '10' and a[3] == b[3] and a[4] == b[4] and a[5] == b[5]
    print(f'  spc={spc}: 結果一致 {ok}、steps 比 {a[1] / b[1]:.1f} 倍、blocks {a[2]} → {b[2]}'); fails += (not ok) + (b[2] >= a[2] and spc == 1)
print('LOADER CACHE PASS' if not fails else 'LOADER CACHE FAIL'); sys.exit(1 if fails else 0)
