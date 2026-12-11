#!/usr/bin/env python3
# sdf_cdc_v0.1.py  版: 0.1  作成: 2026-12-10  ライセンス: MIT
# 配置配線後の SDF（Gowin、set_option -gen_sdf 1）から、クロック・ドメインをまたぐ経路と非同期入力の取り込みを列挙する。
# 目的: STA は set_clock_groups -asynchronous で切った経路と、クロックの無い入力ポートからの経路を検査しない。
#       それらの経路は配置配線で遅延が変わり、同期化が不十分だと配置配線しだいで壊れる。その候補をすべて挙げる。
# 方法:
#   - INTERCONNECT（元ピン → 先ピン）と各セルの IOPATH（入力 → 出力）で回路グラフを作る。
#   - 順序セルの同期入力は TIMINGCHECK の SETUPHOLD (X) (posedge CLKy) で判定し、その CLKy のクロック源をたどってドメインを決める。
#   - 同期入力から組み合わせ回路を逆にたどり、元の順序セル（CLK→Q などの IOPATH を持つ出力）または入力ポートに行き着くまで探す。
#   - 非同期クリア/プリセット（CLEAR/PRESET → Q）は辿らない（リセットの印加側。解除側の同期化は RTL で確認する）。
#   - RAM16S4/RAM16SDP4 の読み出しは非同期（RAD→DO）なので、記憶内容の元として書き込みクロックのドメインも源に加える。
# 出力: 「源ドメイン → 先ドメイン」ごとに、先のインスタンス（ビット番号を除いた名前）と源のインスタンスの一覧、
#       および先 FF の D に源 FF の Q が論理を通らずに直結しているか（同期化 FF の 1 段目の形か）を示す。
# 使い方: sdf_cdc_v0.1.py <fm11.sdf>
import re, sys, collections
txt = open(sys.argv[1], encoding='utf-8', errors='replace').read()
IC = {}
for m in re.finditer(r'\(INTERCONNECT (\S+) (\S+) \(', txt): IC[m.group(2)] = m.group(1)
CELL = {}
for m in re.finditer(r'\(CELLTYPE "(\w+)"\)\s*\(INSTANCE (\S+)\)(.*?)\n  \)', txt, re.S):
    io = collections.defaultdict(list)   # 出力ピン -> [入力ピン]
    for p in re.finditer(r'\(IOPATH (\S+) (\S+) \(', m.group(3)): io[p.group(2)].append(p.group(1))
    sync = {}   # 同期入力ピン -> クロックピン
    for p in re.finditer(r'\(SETUPHOLD \((?:posedge|negedge) (\S+)\) \((?:posedge|negedge) (\S+)\)', m.group(3)): sync[p.group(1)] = p.group(2)
    CELL[m.group(2)] = (m.group(1), io, sync)
ASYNC = {'CLEAR', 'PRESET'}
CLKPINS = {'CLK', 'CLKA', 'CLKB', 'PCLK', 'FCLK', 'HCLKIN', 'WCLK'}
def split(pin):
    i, _, p = pin.rpartition('/'); return i, p
def clk_domain(pin, depth=0):
    """クロック・ピンからクロック源（PLL/CLKDIV の出力、またはポート）までたどる"""
    src = IC.get(pin)
    if src is None: return 'const'
    i, p = split(src)
    t = CELL.get(i, ('?',))[0]
    if t in ('rPLL', 'CLKDIV'): return src
    if i == '' or t == '?': return 'port:' + src
    if t in ('IBUF',): return clk_domain(i + '/I', depth + 1)
    io = CELL[i][1].get(p, [])
    if len(io) == 1 and depth < 10: return clk_domain(i + '/' + io[0], depth + 1)
    return 'logic:' + src
memo = {}
def sources(pin, stack=()):
    """入力ピン pin の値を決める元の集合 {(ドメイン, 源インスタンス, 直結か)} を返す"""
    if pin in memo: return memo[pin]
    if pin in stack: return set()
    src = IC.get(pin)
    if src is None: return set()
    i, p = split(src)
    if src.endswith('/G') or src.endswith('/V') or 'GND' in i or 'VCC' in i:   # 定数
        memo[pin] = set(); return set()
    if i == '' or i not in CELL:   # トップのポート
        r = {('port:' + src, src, True)}; memo[pin] = r; return r
    t, io, sync = CELL[i]
    if t in ('IBUF', 'IOBUF') and p == 'O':
        r = {('port:' + i.replace('\\', ''), i, True)}; memo[pin] = r; return r
    r = set()
    ins = io.get(p, [])
    seq = [x for x in ins if x in CLKPINS]
    for c in seq: r.add((clk_domain(i + '/' + c), i, True))
    if t in ('RAM16S4', 'RAM16SDP4') and 'CLK' in sync.values(): r.add((clk_domain(i + '/CLK'), i, False))
    for x in ins:
        if x in CLKPINS or x in ASYNC: continue   # 非同期クリア/プリセット（リセットの印加）は辿らない。解除は同期化の対象で別に確認する
        for d, s, _ in sources(i + '/' + x, stack + (pin,)): r.add((d, s, False))
    memo[pin] = r
    return r
def base(n):
    n = n.replace('\\', '')
    n = re.sub(r'_s\d*$', '', n); n = re.sub(r'(_\d+)+$', '', n); n = re.sub(r'\[\d+\]', '[*]', n)
    return n
short = lambda d: d.replace('pll1/CLKOUTP', 'sdclk').replace('pll1/CLKOUT', 'sys54').replace('cdiv/CLKOUT', 'pclk').replace('pll2/CLKOUT', 'clk126')
cross = collections.defaultdict(lambda: collections.defaultdict(set))
direct = collections.defaultdict(lambda: True)
for inst, (t, io, sync) in CELL.items():
    for dpin, cpin in sync.items():
        dd = short(clk_domain(inst + '/' + cpin))
        for sd, si, dr in sources(inst + '/' + dpin):
            sd = short(sd)
            if sd == dd or sd == 'const': continue
            k = (sd, dd); cross[k][base(inst) + '.' + re.sub(r'\[\d+\]', '', dpin)].add(base(si))
            kk = (k, base(inst) + '.' + re.sub(r'\[\d+\]', '', dpin)); direct[kk] = direct[kk] and dr
for k in sorted(cross):
    print(f'== {k[0]} -> {k[1]}  ({len(cross[k])} 先)')
    for dst in sorted(cross[k]):
        srcs = sorted(cross[k][dst])
        tag = '直結' if direct[(k, dst)] else '論理経由'
        print(f'  [{tag}] {dst}  <=  {", ".join(srcs[:6])}{" ..." if len(srcs) > 6 else ""} ({len(srcs)})')
