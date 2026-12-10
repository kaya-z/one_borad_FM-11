#!/usr/bin/env python3
# run_loader_test_v0.1.py  版: 0.1  作成: 2026-12-06  ライセンス: MIT
# ローダ試験: FAT32 イメージ生成 → loader_tb 実行 → 窓/エクステント/レジスタ/画面の検証。
import os as _os
import os, sys, random, subprocess, tempfile, zlib, shutil
HERE = os.path.dirname(os.path.abspath(__file__)); ROOT = os.path.dirname(os.path.dirname(HERE))
import importlib.util
_sp = importlib.util.spec_from_file_location('mkfat32', os.path.join(ROOT, 'tools', 'mkfat32_v0.1.py'))
_m = importlib.util.module_from_spec(_sp); _sp.loader.exec_module(_m); make_image = _m.make_image
ROMDIR = (_os.environ['FM11_EXT'] + '/ROM')
rom = os.path.join(ROOT, 'loader', 'loader_v0.1.rom')
tb = os.path.join(HERE, 'loader_tb')
rnd = random.Random(1)
def rb(n): return bytes(rnd.randrange(256) for _ in range(n))
def real(n, size):
    p = os.path.join(ROMDIR, n)
    if os.path.exists(p):
        d = open(p, 'rb').read()
        if len(d) == size: return d
    return rb(size)
F = {
 'BOOT    ROM': real('boot6809.rom', 4096), 'SUBSYSE ROM': real('subsys_e.rom', 4096),
 'SUBSYS  ROM': real('subsys.rom', 16384), 'KANJI   IMG': rb(262144), 'ANK     ROM': rb(4096),
}
FD0 = rb(1021696); HD = rb(0x13B0000)
fails = 0
def check(c, m):
    global fails
    print(('  OK   ' if c else '  FAIL ') + m)
    if not c: fails += 1
def run(name, files, cfg=None, frag=None, mbr=False, nocard=False, spc=4):
    tmp = tempfile.mkdtemp(prefix='ldt_', dir='/tmp')
    try:
        fl = list(files)
        if cfg is not None: fl.append(('FM11    CFG', cfg))
        img = os.path.join(tmp, 'sd.img')
        open(img, 'wb').write(make_image(fl, spc=spc, mbr=mbr, frag=frag))
        r = subprocess.run([tb, rom, img, tmp] + (['nocard'] if nocard else []), capture_output=True)
        regs = dict(l.split(None, 1) for l in open(tmp + '/regs.txt').read().splitlines())
        scr = open(tmp + '/screen.txt').read()
        ext = [tuple(map(int, l.split())) for l in open(tmp + '/ext.txt')]
        wins = [open(f'{tmp}/win{i}.bin', 'rb').read() for i in range(6)]
        print(f'[{name}] rc={r.returncode} status={regs["status"].strip()} steps={regs["steps"].strip()}')
        return regs, scr, ext, wins, dict(files=fl, tmp=tmp)
    finally:
        pass
def cleanup(i): shutil.rmtree(i['tmp'], ignore_errors=True)
base = list(F.items())
# 1: 正常（MBR 無し、ドライブ無し）
r, s, e, w, i = run('basic', base)
check(r['status'].strip() == '10' and r['done'].strip() == '01', 'status=10 done=01')
for k, (n, win) in enumerate([('BOOT    ROM', 0), ('SUBSYSE ROM', 1), ('SUBSYS  ROM', 2), ('KANJI   IMG', 3), ('ANK     ROM', 4)]):
    check(w[win][:len(F[n])] == F[n], f'window {win} = {n.strip()}')
check('CRC 447CAA6F OK' in s or not os.path.exists(ROMDIR + '/boot6809.rom'), 'BOOT CRC OK 表示')
print(s); cleanup(i)
# 2: MBR + 全ドライブ + 断片化 + CFG
cfg = b'# test\r\nDIP=$A5\r\nMODE=3\r\nBAUD_RS=96\r\nMEM=$0F\n'
r, s, e, w, i = run('mbr+drives', base + [('FD0     IMG', FD0), ('HD0     IMG', HD)], cfg=cfg, mbr=True)
check(r['status'].strip() == '10', 'status=10')
check(r['types'].split()[0] == '01' and r['types'].split()[2] == '0C', f'types {r["types"].strip()} (FD0=01, HD=0C)')
cv = r['cfg'].split()
check(cv[0] == 'A5' and cv[1] == '03' and cv[4] == '60' and cv[2] == '0F', f'cfg {r["cfg"].strip()}')
check(any(x[0] == 0 for x in e) and any(x[0] == 2 for x in e), f'extents {e[:4]}')
print(s); cleanup(i)
# 3: 断片化 FD1（chunk=8 クラスタ）
r, s, e, w, i = run('fragmented', base + [('FD1     IMG', FD0)], frag={'FD1     IMG': 300}, spc=1)
ex1 = [x for x in e if x[0] == 1]
check(len(ex1) > 1 and sum(x[3] for x in ex1) >= 1021696 // 512, f'FD1 extents={len(ex1)} total={sum(x[3] for x in ex1)}')
cleanup(i)
# 3b: 9 エクステント以上は失敗
r, s, e, w, i = run('too fragmented', base + [('FD1     IMG', FD0)], frag={'FD1     IMG': 100}, spc=1)
check(r['status'].strip() == '06', 'status=06 (FRAGMENTED)'); cleanup(i)
# 4: エラー系
r, s, e, w, i = run('nocard', base, nocard=True); check(r['status'].strip() == '02', 'no card → 02'); cleanup(i)
r, s, e, w, i = run('missing', [x for x in base if x[0] != 'SUBSYS  ROM']); check(r['status'].strip() == '04', 'missing → 04'); cleanup(i)
r, s, e, w, i = run('badsize', [(n, d + b'\0') if n == 'BOOT    ROM' else (n, d) for n, d in base]); check(r['status'].strip() == '05', 'size → 05'); cleanup(i)
r, s, e, w, i = run('optional', [x for x in base if x[0] != 'ANK     ROM']); check(r['status'].strip() == '10', 'ANK 無しで完走'); cleanup(i)
print('FAILS:', fails); sys.exit(1 if fails else 0)
