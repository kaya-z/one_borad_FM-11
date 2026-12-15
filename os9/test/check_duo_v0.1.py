# check_duo_v0.1.py  版: 0.1  作成: 2026-12-13  ライセンス: MIT
# duo の結果の照合。使い方: check_duo_v0.1.py main.bin（シミュレーションで DUMP したメイン RAM 1MB）。
# 6809 側の rows[25*79] は連続しているので、参照の絵（25 行 x 79 文字）がそのまま RAM にあるかを探す。
import sys, os
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import importlib.util
sp = importlib.util.spec_from_file_location('mandref', os.path.join(os.path.dirname(os.path.abspath(__file__)), 'mandref_v0.1.py')); mr = importlib.util.module_from_spec(sp); sp.loader.exec_module(mr)
ram = open(sys.argv[1], 'rb').read()
pic = mr.duo_picture()
print('reference picture:'); [print(pic[r * 79:(r + 1) * 79].decode()) for r in range(25)]
i = ram.find(pic)
print('PASS: the whole picture is in RAM at %06x' % i if i >= 0 else 'FAIL: the picture is not in RAM')
if i < 0:
    best = 0
    for r in range(25):
        n = ram.count(pic[r * 79:(r + 1) * 79]); best += n > 0
    print('rows found in RAM: %d / 25' % best)
sys.exit(0 if i >= 0 else 1)
