#!/usr/bin/env python3
# run_worst_v0.1.py  版: 0.1  作成: 2026-12-06  ライセンス: MIT
# 目的: mc6809u の「1 バスサイクルの最大クロック数」を、命令ごとに網羅して測る（E 周期の枠 = 27 クロックに収まるかの確認）。
# ケース: 全オペコード 256、プレフィックス $10/$11 × 第 2 バイト 256、PSHS/PULS/PSHU/PULU × マスク 256、
#         インデックス系 8 命令 × ポストバイト 256、TFR/EXG × レジスタ指定 256（計 4,352）。各ケースを $1000 に置き、60 バスサイクル実行して MAXBUSY を取る。
# 使い方: run_worst_v0.1.py [DUT ファイル名（rtl/subcpu 内、既定 mc6809u_v0.3.v）] [枠（既定 27）]
import os, sys, subprocess, tempfile, shutil
from concurrent.futures import ThreadPoolExecutor
HERE = os.path.dirname(os.path.abspath(__file__)); DUT = sys.argv[1] if len(sys.argv) > 1 else 'mc6809u_v0.3.v'; LIM = int(sys.argv[2]) if len(sys.argv) > 2 else 27
cases = [('op', op, [op, 0, 0, 0, 0]) for op in range(256)]
cases += [('pf%02x' % p, b, [p, b, 0, 0, 0, 0]) for p in (0x10, 0x11) for b in range(256)]
cases += [('ps%02x' % op, m, [op, m, 0, 0]) for op in (0x34, 0x35, 0x36, 0x37) for m in range(256)]
cases += [('ix%02x' % op, pb, [op, pb, 0x00, 0x10, 0, 0]) for op in (0xA6, 0xA7, 0xAF, 0xEC, 0x30, 0xAD, 0x6E, 0x6C) for pb in range(256)]
cases += [('tx%02x' % op, r, [op, r, 0, 0]) for op in (0x1E, 0x1F) for r in range(256)]
T = tempfile.mkdtemp(prefix='worst_', dir='/tmp')
try:
    open(T + '/pins.hex', 'w').write('1f\n' * 100)
    tb = open(HERE + '/tb_v0.1.v', encoding='utf-8').read()
    import re; tb = re.sub(r'NCYC = \d+', 'NCYC = 60', tb).replace('PINS = ""', 'PINS = "%s/pins.hex"' % T)
    nw = int(os.environ.get('FM11_JOBS', os.cpu_count() or 4))
    for w in range(nw):
        os.makedirs('%s/w%d' % (T, w)); open('%s/w%d/tb.v' % (T, w), 'w', encoding='utf-8').write(tb.replace('PROG = "prog_v0.1.hex"', 'PROG = "%s/w%d/cur.hex"' % (T, w)))
        subprocess.run(['iverilog', '-g2012', '-I' + HERE + '/..', '-o', '%s/w%d/sim' % (T, w), '%s/w%d/tb.v' % (T, w), HERE + '/../' + DUT], check=True)
    def run(w):
        out = []
        for i in range(w, len(cases), nw):
            n, a, bs = cases[i]; m = [0x12] * 65536
            for k, v in enumerate(bs): m[0x1000 + k] = v
            m[0xFFFE] = 0x10; m[0xFFFF] = 0x00
            open('%s/w%d/cur.hex' % (T, w), 'w').write(''.join('%02x\n' % v for v in m))
            o = subprocess.run(['vvp', '%s/w%d/sim' % (T, w)], capture_output=True, text=True).stdout
            mm = re.search(r'MAXBUSY (\d+) UNIMPL (\d+)', o); out.append((int(mm.group(1)) if mm else 999, int(mm.group(2)) if mm else 1, n, a))
        return out
    with ThreadPoolExecutor(nw) as ex: rows = [r for part in ex.map(run, range(nw)) for r in part]
    rows.sort(reverse=True); mx = rows[0][0]
    print('cases %d  max clocks %d  (limit %d)  unimpl cases %d' % (len(rows), mx, LIM, sum(1 for r in rows if r[1])))
    for r in rows[:5]: print('  %d  %s %02x' % (r[0], r[2], r[3]))
    sys.exit(0 if mx <= LIM and not any(r[1] for r in rows) else 1)
finally:
    shutil.rmtree(T, ignore_errors=True)
