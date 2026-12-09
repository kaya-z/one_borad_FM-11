# gen_random_v0.1.py  版: 0.1  作成: 2026-12-06  ライセンス: MIT
# 使い方: python3 -I gen_random_v0.1.py シード 出力prog.hex 出力pins.hex サイクル数 [割り込み有無 0/1]
import random, sys
seed = int(sys.argv[1]); out = sys.argv[2]; pout = sys.argv[3]; n = int(sys.argv[4]); ints = int(sys.argv[5]) if len(sys.argv) > 5 else 1
r = random.Random(seed)
m = [r.randrange(256) for _ in range(65536)]
bias = int(sys.argv[6]) if len(sys.argv) > 6 else 0
if bias:   # スタック/割り込み系の命令を散りばめる（ランダムだけでは到達しにくい）
    seqs = [[0x10, 0xCE, 0x80, 0x00], [0x10, 0xCE, 0x40, 0x00], [0xCE, 0x20, 0x00], [0x1C, 0xAF], [0x1C, 0x00], [0x1C, 0xEF],
            [0x3C, 0xEF], [0x3C, 0xAF], [0x13], [0x3F], [0x10, 0x3F], [0x11, 0x3F], [0x3B], [0x39], [0x3A], [0x1A, 0x50]]
    for _ in range(3000):
        q = r.choice(seqs + [[0x34, r.randrange(256)], [0x35, r.randrange(256)], [0x36, r.randrange(256)], [0x37, r.randrange(256)],
                       [0x10, r.randrange(0x20, 0x30), r.randrange(256), r.randrange(256)], [r.choice([0x10, 0x11]), r.randrange(256), r.randrange(256), r.randrange(256)]])
        a = r.randrange(0x100, 0xF000)
        for k, v in enumerate(q): m[a + k] = v
open(out, 'w').write(''.join('%02x\n' % v for v in m))
pins = []; cur = 0x1F; hold = 0
for i in range(n):
    if hold == 0:
        cur = 0x1F
        if ints and r.random() < 0.02:
            cur &= ~(1 << r.choice([0, 1, 2, 3, 3]))
            if r.random() < 0.002: cur &= ~0x10
            hold = r.randrange(1, 8)
    else: hold -= 1
    pins.append(cur)
open(pout, 'w').write(''.join('%02x\n' % v for v in pins))
