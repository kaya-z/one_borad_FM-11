# gen_pins_v0.1.py  版: 0.1  作成: 2026-12-06  ライセンス: MIT
# 使い方: python3 -I gen_pins_v0.1.py シード 出力pins.hex サイクル数 確率(例 0.002)
import random, sys
r = random.Random(int(sys.argv[1])); n = int(sys.argv[3]); pr = float(sys.argv[4])
out = []; hold = 0; cur = 0x1F
for i in range(n):
    if hold == 0:
        cur = 0x1F
        if r.random() < pr:
            cur &= ~(1 << r.choice([0, 1, 2, 3])); hold = r.randrange(1, 40)
    else: hold -= 1
    out.append(cur)
open(sys.argv[2], 'w').write(''.join('%02x\n' % v for v in out))
