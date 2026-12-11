#!/usr/bin/env python3
# sdf_ram16_paths_v0.2.py  版: 0.2（v0.1 から: --src bsram で BSRAM（SDPB/SP/pROM/pROMX9）の DO から始まる経路の余裕も出す。
#   BSRAM は SDF に CLKB（CLK）→ DO の IOPATH があるので、余裕 = T + clk(先) − setup − (clk(BSRAM) + tCO) − path（STA と同じ意味の実余裕）。
#   目的: Gowin の SDF では BSRAM の tCO が 3 コーナーとも同じ値（2.260 ns）なので、BSRAM 出力から始まる経路の余裕の分布をビルド間で比べる）
#   作成: 2026-12-11。以下 v0.1 の説明:
# sdf_ram16_paths_v0.1.py  版: 0.1  作成: 2026-12-10  ライセンス: MIT
# 分散 RAM（RAM16S4 / RAM16SDP4）の「書き込み → 読み出し」経路の余裕を、配置配線後の SDF（Gowin、set_option -gen_sdf 1）から求める。
# 背景: Gowin の STA（1.9.11.03 教育版）には RAM16 の書き込みクロック → DO のタイミング・アークが無い
#       （report_timing -from [get_pins {core/mmr_mmr*/CLK}] が "No setup paths"）。SDF にも RAD → DO の IOPATH しか無い。
#       そのため「書いたクロックの次のエッジで、新しい DO を FF が取り込む」経路はどこも検査されていない。
# 方法: SDF の INTERCONNECT と組み合わせセルの IOPATH で回路グラフを作り、各 RAM16 の DO ピンから
#       同期入力（TIMINGCHECK SETUPHOLD のデータ側。FF の D/CE/SET/RESET、BSRAM の入力など）と出力ポートまでの最長遅延を求める。
#       順序セルの CLK → Q は辿らない（そこで経路が切れる）。RAM16 の RAD → DO は組み合わせとして辿る。
# 余裕の式（クロック周期 T、遅延はすべて SDF の同じコーナー）:
#   slack0 = T + clk(先の CLK) − setup(先) − clk(RAM16 の CLK) − path(DO → 先)
#   実際の余裕 = slack0 − tW2DO（RAM16 内部の書き込みクロック → DO。Gowin は値を公表していない）
#   つまり tW2DO < slack0 なら間に合う。slack0 は tW2DO の許容上限。
# 使い方: sdf_ram16_paths_v0.2.py <fm11.sdf> [--period 18.518] [--corner 0|1|2（best/typ/worst、既定 2）] [--top N] [--src ram16|bsram]
import re, sys, collections
args = sys.argv[1:]
sdf = args[0]
T = float(args[args.index('--period') + 1]) if '--period' in args else 18.518
CORNER = int(args[args.index('--corner') + 1]) if '--corner' in args else 2
TOP = int(args[args.index('--top') + 1]) if '--top' in args else 3
SRC = args[args.index('--src') + 1] if '--src' in args else 'ram16'
txt = open(sdf, encoding='utf-8', errors='replace').read()
def dval(s):
    """'(a:b:c)' が 1 つ以上並んだ文字列から、指定コーナーの値の最大を返す"""
    v = [float(t.split(':')[CORNER]) for t in re.findall(r'\(([-\d.]+:[-\d.]+:[-\d.]+)\)', s)]
    return max(v) if v else 0.0
IC = {}       # 先ピン -> (元ピン, 遅延)
FAN = collections.defaultdict(list)   # 元ピン -> [(先ピン, 遅延)]
for m in re.finditer(r'\(INTERCONNECT (\S+) (\S+) ((?:\([-\d.:]+\)\s*)+)\)', txt):
    d = dval(m.group(3)); IC[m.group(2)] = (m.group(1), d); FAN[m.group(1)].append((m.group(2), d))
CLKPINS = {'CLK', 'CLKA', 'CLKB', 'PCLK', 'FCLK', 'HCLKIN', 'WCLK'}
CELL = {}
TCO = {}
for m in re.finditer(r'\(CELLTYPE "(\w+)"\)\s*\(INSTANCE (\S+)\)(.*?)\n  \)', txt, re.S):
    comb = collections.defaultdict(list)   # 入力ピン -> [(出力ピン, 遅延)]（組み合わせのみ）
    for p in re.finditer(r'\(IOPATH (\S+) (\S+) ((?:\([-\d.:]+\)\s*)+)\)', m.group(3)):
        if p.group(1) in CLKPINS: continue
        comb[p.group(1)].append((p.group(2), dval(p.group(3))))
    setup = {}   # 同期入力ピン -> (クロック・ピン, setup)
    for p in re.finditer(r'\(SETUPHOLD \((?:posedge|negedge) (\S+)\) \((?:posedge|negedge) (\S+)\) ((?:\([-\d.:]+\)\s*)+)\)', m.group(3)):
        s = dval(re.findall(r'\([-\d.:]+\)', p.group(3))[0])
        if p.group(1) not in setup or s > setup[p.group(1)][1]: setup[p.group(1)] = (p.group(2), s)
    CELL[m.group(2)] = (m.group(1), comb, setup)
    tco = {}   # クロック → 出力（BSRAM 用）
    for p in re.finditer(r'\(IOPATH (\S+) (\S+) ((?:\([-\d.:]+\)\s*)+)\)', m.group(3)):
        if p.group(1) in CLKPINS: tco[p.group(2)] = (p.group(1), max(tco.get(p.group(2), ('', 0))[1], dval(p.group(3))))
    TCO[m.group(2)] = tco
def split(pin):
    i, _, p = pin.rpartition('/'); return i, p
def clk_arrival(pin, depth=0):
    """クロック・ピンへの到着時刻（PLL/CLKDIV 出力を 0 とする）と、その源"""
    if pin not in IC: return 0.0, 'const'
    src, d = IC[pin]; i, p = split(src)
    t = CELL.get(i, ('?',))[0]
    if t in ('rPLL', 'CLKDIV') or t == '?' or depth > 10: return d, src
    for x, outs in CELL[i][1].items():
        for o, dd in outs:
            if o == p:
                a, s = clk_arrival(i + '/' + x, depth + 1); return a + dd + d, s
    return d, src
best = {}   # ピン -> (DO からの最長遅延, 終点ピン, 終点の余裕計算用 (clk, setup))
sys.setrecursionlimit(100000)
def longest(pin, stack=frozenset()):
    """ピン pin（出力ピン）から、同期入力・出力ポートまでの最長遅延の終点一覧 [(遅延, 終点)]（終点ごとに最大）"""
    if pin in best: return best[pin]
    r = {}
    for dst, d in FAN.get(pin, []):
        i, p = split(dst)
        if i not in CELL:   # 出力ポート
            r[dst] = max(r.get(dst, -1), d); continue
        t, comb, setup = CELL[i]
        if p in setup:
            r[dst] = max(r.get(dst, -1), d)
        for o, dd in comb.get(p, []):
            op = i + '/' + o
            if op in stack: continue
            for e, v in longest(op, stack | {op}).items():
                if d + dd + v > r.get(e, -1): r[e] = d + dd + v
    best[pin] = r
    return r
def base(n):
    n = n.replace('\\', '')
    n = re.sub(r'_s\d*$', '', n); n = re.sub(r'(_\d+)+$', '', n); n = re.sub(r'\[\d+\]', '[*]', n)
    return n
groups = collections.defaultdict(list)   # RAM16 の名前 -> [(slack0, RAM16 インスタンス, DO, 終点, path, clk_src, clk_dst, setup)]
BSRAM_T = ('SDPB', 'SDPX9B', 'SP', 'SPX9', 'DPB', 'DPX9B', 'pROM', 'pROMX9')
for inst, (t, comb, setup) in CELL.items():
    if SRC == 'ram16':
        if t not in ('RAM16S4', 'RAM16SDP4'): continue
        cs, csrc = clk_arrival(inst + '/CLK')
        outs = sorted({o for v in comb.values() for o, _ in v}); tc = {}
    else:
        if t not in BSRAM_T: continue
        tc = TCO[inst]; outs = sorted(tc)
        if not outs: continue
    for o in outs:
        if SRC != 'ram16':
            ckp, tco = tc[o]; cs, csrc = clk_arrival(inst + '/' + ckp); cs += tco
        for e, path in longest(inst + '/' + o).items():
            ei, ep = split(e)
            if ei in CELL:
                ck, su = CELL[ei][2][ep]; cd, dsrc = clk_arrival(ei + '/' + ck)
                if dsrc != csrc: continue   # 別ドメイン（CDC は sdf_cdc_v0.1.py で扱う）
                s0 = T + cd - su - cs - path
            else:
                cd, su = 0.0, 0.0; s0 = float('nan')   # 出力ポート（ここでは扱わない）
                continue
            groups[base(inst)].append((s0, inst.replace('\\', ''), o, e.replace('\\', ''), path, cs, cd, su))
names = ['best', 'typ', 'worst']
print(f'# SDF: {sdf}  コーナー: {names[CORNER]}  周期 T = {T} ns')
print(f'# slack0 = T + clk(先) - setup - clk(RAM16) - path。tW2DO（RAM16 内部の書き込み→DO）がこれ未満なら間に合う。' if SRC == 'ram16' else '# 余裕 = T + clk(先) - setup - (clk(BSRAM) + tCO) - path（STA と同じ意味）。clk 源の値は tCO を含む')
print(f'{"RAM16（グループ）":40} {"最小 slack0":>10} {"経路数":>6}  最悪の経路（RAM16/DO → 終点, path, clk 源/先）')
for g in sorted(groups, key=lambda g: min(x[0] for x in groups[g])):
    v = sorted(groups[g]); s = v[0]
    print(f'{g:40} {s[0]:10.3f} {len(v):6}  {s[1]}/{s[2]} -> {s[3]}  path {s[4]:.3f}  clk {s[5]:.3f}/{s[6]:.3f}')
    for x in v[1:TOP]:
        print(f'{"":40} {x[0]:10.3f} {"":6}  {x[1]}/{x[2]} -> {x[3]}  path {x[4]:.3f}')
