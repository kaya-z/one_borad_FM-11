# check_race_v0.1.py  版: 0.1  作成: 2026-12-13  ライセンス: MIT
# race（試験版 NR 行）の結果の照合。使い方: check_race_v0.1.py main.bin z80.bin NR
#   Z80 の行（Z80 の 4000h から 1 行 160 バイト、k = 0..NR-1）が、参照の race_row(k, -1) と一致するか。
#   6809 の行は、試験版が配列 chk に保存している。参照の race_row(k, +1) が、メイン RAM に（1 行ずつ）あるか。
import sys, os, importlib.util
sp = importlib.util.spec_from_file_location('mandref', os.path.join(os.path.dirname(os.path.abspath(__file__)), 'mandref_v0.1.py')); mr = importlib.util.module_from_spec(sp); sp.loader.exec_module(mr)
main = open(sys.argv[1], 'rb').read(); z = open(sys.argv[2], 'rb').read(); nr = int(sys.argv[3])
bad = 0
for k in range(nr):
    zr = z[0x4000 + k * 160: 0x4000 + (k + 1) * 160]; ref = mr.race_row(k, -1)
    ok = zr == ref; bad += not ok
    print('Z80  row %d: %s' % (k, 'ok' if ok else 'MISMATCH (first diff at %s)' % next((i for i in range(160) if zr[i] != ref[i]), None)))
for k in range(nr):
    ref = mr.race_row(k, +1); n = main.count(ref); ok = n > 0; bad += not ok
    print('6809 row %d: %s (found %d)' % (k, 'ok' if ok else 'NOT FOUND', n))
print('PASS' if not bad else 'FAIL'); sys.exit(1 if bad else 0)
