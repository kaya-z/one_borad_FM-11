#!/usr/bin/env python3
# sdram_io_timing_v0.1.py  版: 0.1  作成: 2026-12-10  ライセンス: MIT
# 内蔵 SDRAM（GW2AR-18）の入出力タイミング解析。Gowin P&R が出力した SDF（set_option -gen_sdf 1）から FPGA 側の実遅延を集め、
# SDRAM クロック位相（PSDA 0..15）ごとにコマンド・書き込み・読み取りの余裕を計算する。
# 背景: Gowin の STA は内蔵 SDRAM のポートに I/O 制約を付けると P&R が落ちる（1.9.11.03 教育版）ため、STA の代わりに SDF を読む。
# 使い方: sdram_io_timing_v0.1.py <fm11.sdf> [--tac 5.4] [--toh 2.5] [--tis 1.5] [--tih 0.8] [--tlz 1.0] [--thz 5.4]
# 時刻の原点: PLL の CLKOUT（sys54）の立ち上がり（PLL 出力ピン）。CLKOUTP は PSDA*T/16 遅れる（UG286 表 5-7）。
# 前提（設計文書 docs/old/FM11AD2P_sdram_timing_verify_v0.1.md §2 に根拠）:
#   - SDRAM の CL=2、BL=1。READ を取り込んだ SDRAM のエッジ E から、データは E+(CL-1)T+tAC 〜 E+CL*T+tOH の間有効。
#   - sdram_ctrl（v0.5/v0.6）は READ を登録したエッジ n から数えて n+3 のエッジで IOB の dq_q に取り込む（RD_SMP=CL+2、dq_q 経由）。
#   - FPGA のパッドと SDRAM ダイの間（パッケージ内）の遅延は、クロックと信号で等しいとみなす（相殺）。
#   - 同じダイ・同じ動作条件では遅延はそろって動く。各コーナー（best/typ/worst）を別々に計算し、さらに悲観値（遅い側と速い側を混ぜる）も出す。
import re, sys, argparse
ap = argparse.ArgumentParser()
ap.add_argument('sdf'); ap.add_argument('--tac', type=float, default=5.4); ap.add_argument('--toh', type=float, default=2.5)
ap.add_argument('--tis', type=float, default=1.5); ap.add_argument('--tih', type=float, default=0.8)
ap.add_argument('--tlz', type=float, default=1.0); ap.add_argument('--thz', type=float, default=5.4)
ap.add_argument('--cl', type=int, default=2); ap.add_argument('--cap', type=int, default=3, help='READ 登録エッジから dq_q 取り込みエッジまでのクロック数')
ap.add_argument('--freq', type=float, default=54.0)
A = ap.parse_args()
T = 1000.0 / A.freq
txt = open(A.sdf, encoding='utf-8', errors='replace').read()
tri = lambda s: tuple(float(x) for x in s.split(':'))
IC = {}   # 宛先ピン -> (元ピン, (b,t,w))
for m in re.finditer(r'\(INTERCONNECT (\S+) (\S+) \(([-\d.:]+)\)\)', txt): IC[m.group(2)] = (m.group(1), tri(m.group(3)))
CELL = {}  # インスタンス -> {(from,to): (b,t,w)}, setup/hold
for m in re.finditer(r'\(CELLTYPE "(\w+)"\)\s*\(INSTANCE (\S+)\)(.*?)\n  \)', txt, re.S):
    d = {'type': m.group(1), 'io': {}, 'su': (0, 0, 0), 'hd': (0, 0, 0)}
    for p in re.finditer(r'\(IOPATH (\S+) (\S+) \(([-\d.:]+)\)\)', m.group(3)): d['io'][(p.group(1), p.group(2))] = tri(p.group(3))
    s = re.search(r'\(SETUPHOLD \(posedge D\) \(posedge CLK\) \(([-\d.:]+)\) \(([-\d.:]+)\)\)', m.group(3))
    if s: d['su'], d['hd'] = tri(s.group(1)), tri(s.group(2))
    CELL[m.group(2)] = d
def inst(pin): return pin.rsplit('/', 1)[0]
def back_to_ff(pin):
    """pin（バッファの入力）から元の FF の Q まで遡り、(FF インスタンス, 配線+ゼロ遅延セルの遅延) を返す"""
    acc = [0.0, 0.0, 0.0]; p = pin
    for _ in range(8):
        src, dl = IC[p]; acc = [a + b for a, b in zip(acc, dl)]
        i = inst(src); c = CELL.get(i)
        if src.endswith('/Q') and c and c['type'].startswith('DFF'): return i, acc
        if c and len(c['io']) == 1:   # INV/BUF（ゼロ遅延のことが多い）
            (fi, fo), dd = next(iter(c['io'].items())); acc = [a + b for a, b in zip(acc, dd)]; p = i + '/' + fi; continue
        if src.endswith('/G') or 'GND' in src or 'VCC' in src: return None, acc
        raise RuntimeError('unknown driver ' + src)
    raise RuntimeError('too deep ' + pin)
def clk_arr(ff):
    src, dl = IC[ff + '/CLK']
    if src != 'pll1/CLKOUT': raise RuntimeError(ff + ' clock from ' + src)
    return dl
def add(*xs): return tuple(sum(v[k] for v in xs) for k in range(3))
res = {'out': [], 'oe': [], 'in': []}
for b in sorted(CELL):
    if not (b.startswith('O_sdram_') or b.startswith('IO_sdram_dq_')) or not (b.endswith('_obuf') or b.endswith('_iobuf')): continue
    c = CELL[b]
    if b == 'O_sdram_clk_obuf': continue
    ff, d = back_to_ff(b + '/I')
    if ff is None: continue   # 定数（cs_n = 0 など）
    res['out'].append((b, add(clk_arr(ff), CELL[ff]['io'][('CLK', 'Q')], tuple(d), c['io'][('I', 'IO' if c['type'] == 'IOBUF' else 'O')])))
    if c['type'] == 'IOBUF':
        ff2, d2 = back_to_ff(b + '/OEN')
        res['oe'].append((b, add(clk_arr(ff2), CELL[ff2]['io'][('CLK', 'Q')], tuple(d2), c['io'][('OEN', 'IO')])))
        # 入力: IO -> O -> dq_q の D。宛先 FF を探す
        dst = [k for k, (s, _) in IC.items() if s == b + '/O']
        for k in dst:
            f = inst(k)
            if CELL.get(f, {}).get('type', '').startswith('DFF'):
                res['in'].append((b, add(c['io'][('IO', 'O')], IC[k][1]), clk_arr(f), CELL[f]['su'], CELL[f]['hd']))
ck = add(IC['O_sdram_clk_obuf/I'][1], CELL['O_sdram_clk_obuf']['io'][('I', 'O')])
assert IC['O_sdram_clk_obuf/I'][0] == 'pll1/CLKOUTP'
names = ['best', 'typ', 'worst']
print(f'T = {T:.3f} ns, CL={A.cl}, capture edge n+{A.cap}; SDRAM: tAC={A.tac} tOH={A.toh} tIS={A.tis} tIH={A.tih} tLZ={A.tlz} tHZ={A.thz} (tAC は DS226 公表値、他は仮定)')
print(f'outputs {len(res["out"])}, OE {len(res["oe"])}, inputs {len(res["in"])}')
for k in range(3):
    o = [v[1][k] for v in res['out']]; e = [v[1][k] for v in res['oe']]; i = [v[1][k] for v in res['in']]; ci = [v[2][k] for v in res['in']]
    print(f'[{names[k]:5}] out pad {min(o):.3f}..{max(o):.3f}  OE pad {min(e):.3f}..{max(e):.3f}  clk pad (+phase) {ck[k]:.3f}  in pad->D {min(i):.3f}..{max(i):.3f}  dq_q CLK {min(ci):.3f}..{max(ci):.3f}  su/hd {res["in"][0][3][k]}/{res["in"][0][4][k]}')
def analyse(k_lo, k_hi, label):
    """k_lo: 速い側に使うコーナー、k_hi: 遅い側に使うコーナー（同じなら単一コーナー）"""
    o_mn = min(v[1][k_lo] for v in res['out']); o_mx = max(v[1][k_hi] for v in res['out'])
    e_mn = min(v[1][k_lo] for v in res['oe']); e_mx = max(v[1][k_hi] for v in res['oe'])
    i_mn = min(v[1][k_lo] for v in res['in']); i_mx = max(v[1][k_hi] for v in res['in'])
    c_mn = min(v[2][k_lo] for v in res['in']); c_mx = max(v[2][k_hi] for v in res['in'])
    su = res['in'][0][3][k_hi]; hd = res['in'][0][4][k_hi]
    print(f'\n== {label}  (slack ns; 負 = 違反)')
    print(' P  deg  clk@pad  E      cmd_su cmd_hd | rd_su  rd_hd | wr05_oe_su wr05_oe_hd | wr06_oe_su wr06_oe_hd | duty18 duty19')
    for p in range(16):
        # SDRAM クロックのパッドでの立ち上がり（クロック経路は k_lo..k_hi の範囲。悲観側を各検査で選ぶ）
        ckp_lo = p * T / 16 + ck[k_lo]; ckp_hi = p * T / 16 + ck[k_hi]
        # コマンドを取り込むエッジ E: 出力が遅い側で間に合う最初のエッジ（typ のクロックで決め、余裕は悲観側で計算）
        ckp = p * T / 16 + ck[1]
        E = ckp
        while E < o_mx + A.tis - 1e-9 - 0: E += T
        while E - T >= o_mx + A.tis: E -= T
        Elo = E - ckp + ckp_lo; Ehi = E - ckp + ckp_hi
        cmd_su = Elo - (o_mx + A.tis)            # 今のコマンドが E に間に合うか
        cmd_hd = (T + o_mn) - (Ehi + A.tih)        # 次のコマンドに変わるのが E + tIH より後か
        C_lo = A.cap * T + c_mn; C_hi = A.cap * T + c_mx
        rd_su = C_lo - su - (Ehi + (A.cl - 1) * T + A.tac + i_mx)
        rd_hd = (Elo + A.cl * T + A.toh + i_mn) - (C_hi + hd)
        # 書き込み v0.5: OE は WR と同じエッジでオン、次のエッジでオフ（データは保持）。v0.6: 1 クロック前にオン、1 クロック後にオフ
        w5_su = Elo - (e_mx + A.tis); w5_hd = (T + e_mn) - (Ehi + A.tih)
        w6_su = Elo - (e_mx - T + A.tis); w6_hd = (2 * T + e_mn) - (Ehi + A.tih)
        d18 = (8 - p) % 16; ok18 = 'ok' if d18 not in (0, 1, 15) else f'NG({d18}/16)'
        print(f'{p:2X} {p*22.5:5.1f} {ckp:6.2f} {E:6.2f}  {cmd_su:6.2f} {cmd_hd:6.2f} | {rd_su:6.2f} {rd_hd:6.2f} | {w5_su:10.2f} {w5_hd:10.2f} | {w6_su:10.2f} {w6_hd:10.2f} | {ok18:7} ok')
for k in range(3): analyse(k, k, names[k] + ' コーナー')
analyse(0, 2, '悲観（速い側 best・遅い側 worst を混ぜる）')
