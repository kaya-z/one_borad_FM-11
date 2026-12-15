# mandref_v0.1.py  版: 0.1  作成: 2026-12-13  ライセンス: MIT
# duo / race の固定小数点（Q8）マンデルブロの参照実装。duo.asm（6809）・duoz80.asm（Z80）と同じ演算（符号つき 16 ビット、乗算は絶対値の積を 256 で割って切り捨て、符号を戻す）。
def s16(v):
    v &= 0xFFFF
    return v - 65536 if v & 0x8000 else v
def mulq(p, q):
    sg = (p < 0) != (q < 0)
    r = (abs(p) * abs(q)) >> 8
    r &= 0xFFFF
    return s16(-r if sg else r)
def iters(ca, cb):
    a, b = s16(ca), s16(cb)
    a2, b2 = mulq(a, a), mulq(b, b)
    it = 0
    while True:
        t = s16(a2 - b2 + ca)
        b = s16(2 * mulq(a, b) + cb)
        a = t
        a2, b2 = mulq(a, a), mulq(b, b)
        if ((a2 + b2) & 0xFFFF) >= 1025:
            break
        it += 1
        if it >= 16:
            break
    return it
def duo_picture():
    out = bytearray()
    for row in range(25):
        cb = row * 21 - 252
        for x in range(79):
            it = iters(-468 + 12 * x, cb)
            out.append(ord(' ') if it == 16 else (ord('0') + it if it < 10 else ord('A') + it - 10))
    return bytes(out)
def race_color(it):
    if it == 16: return 0
    c = (it >> 1) + 1
    return c if c < 8 else 7
def race_row(k, sign):   # k = 0..49、sign = +1（6809、下半分）/ -1（Z80、上半分）。cb = ±(k*6+3)
    cb = sign * (k * 6 + 3)
    return bytes(race_color(iters(-560 + 5 * x, cb)) for x in range(160))
