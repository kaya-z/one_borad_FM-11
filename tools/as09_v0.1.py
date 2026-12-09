#!/usr/bin/env python3
# as09_v0.1.py  版: 0.1  作成: 2026-12-06  ライセンス: MIT
# 目的: ローダ・プログラム（6809、MC6809 のみ。6309 の命令は使わない）をアセンブルする、独自の小さな 2 パス・アセンブラ。
# 使い方: as09_v0.1.py src.asm -o out.bin [--base 0xF000 --size 4096 --fill 0xFF] [-l list.txt] [-s syms.txt]
# 構文: 行頭の名前 = ラベル（コロン可）。`NAME EQU 式`。ORG、FCB、FDB、FCC "文字列"、FCZ "文字列"（末尾 0）、RMB n、END。`;` 以降は注釈。
#   式: 10 進、$16進、%2進、'c、記号、+ - * / & | ^ << >> ( )、`*` は現在のアドレス。`<式` は下位バイトまたは直接ページ、`>式` は上位バイトまたは拡張を明示する。
#   直接アドレッシングは `<` を付けたときだけ使う（自動判定しない。前方参照でサイズが変わるのを避けるため）。
#   間接 `[...]`、`,R+` `,R++` `,-R` `,--R`、`A,R` `B,R` `D,R`、`n,R`、`n,PC`（=PCR）に対応。
#   ※ 6809 の命令表は MC6809 のプログラミング・マニュアルに基づく。検証は Sim09 での実行テスト（loader/test）で行う。
import sys, re, argparse

REGX = {'X': 0, 'Y': 1, 'U': 2, 'S': 3}
TFRR = {'D': 0, 'X': 1, 'Y': 2, 'U': 3, 'S': 4, 'PC': 5, 'A': 8, 'B': 9, 'CC': 10, 'DP': 11}
PSHR = {'CC': 0x01, 'A': 0x02, 'B': 0x04, 'D': 0x06, 'DP': 0x08, 'X': 0x10, 'Y': 0x20, 'U': 0x40, 'S': 0x40, 'PC': 0x80}

INH = {'NOP': 0x12, 'SYNC': 0x13, 'DAA': 0x19, 'SEX': 0x1D, 'RTS': 0x39, 'ABX': 0x3A, 'RTI': 0x3B, 'MUL': 0x3D, 'SWI': 0x3F,
       'SWI2': 0x103F, 'SWI3': 0x113F}
RMW = {'NEG': 0x0, 'COM': 0x3, 'LSR': 0x4, 'ROR': 0x6, 'ASR': 0x7, 'ASL': 0x8, 'LSL': 0x8, 'ROL': 0x9, 'DEC': 0xA, 'INC': 0xC,
       'TST': 0xD, 'JMP': 0xE, 'CLR': 0xF}
BR = {'BRA': 0x0, 'BRN': 0x1, 'BHI': 0x2, 'BLS': 0x3, 'BCC': 0x4, 'BHS': 0x4, 'BCS': 0x5, 'BLO': 0x5, 'BNE': 0x6, 'BEQ': 0x7,
      'BVC': 0x8, 'BVS': 0x9, 'BPL': 0xA, 'BMI': 0xB, 'BGE': 0xC, 'BLT': 0xD, 'BGT': 0xE, 'BLE': 0xF}
AB8 = {'SUB': 0x0, 'CMP': 0x1, 'SBC': 0x2, 'AND': 0x4, 'BIT': 0x5, 'LD': 0x6, 'ST': 0x7, 'EOR': 0x8, 'ADC': 0x9, 'OR': 0xA, 'ADD': 0xB}
# 16 ビット: 名前 -> (プリフィクス, 基準 0x80/0xC0, 下位ニブル, 即値あり)
W16 = {'SUBD': (0, 0x80, 3, 1), 'ADDD': (0, 0xC0, 3, 1), 'CMPX': (0, 0x80, 0xC, 1), 'CMPY': (0x10, 0x80, 0xC, 1),
       'CMPS': (0x11, 0x80, 0xC, 1), 'CMPD': (0x10, 0x80, 3, 1), 'CMPU': (0x11, 0x80, 3, 1), 'LDX': (0, 0x80, 0xE, 1),
       'LDY': (0x10, 0x80, 0xE, 1), 'LDD': (0, 0xC0, 0xC, 1), 'LDS': (0x10, 0xC0, 0xE, 1), 'LDU': (0, 0xC0, 0xE, 1),
       'STX': (0, 0x80, 0xF, 0), 'STY': (0x10, 0x80, 0xF, 0), 'STD': (0, 0xC0, 0xD, 0), 'STS': (0x10, 0xC0, 0xF, 0),
       'STU': (0, 0xC0, 0xF, 0), 'JSR': (0, 0x80, 0xD, 0)}


class AsmError(Exception):
    pass


def emit_op(op):
    return bytes([op >> 8, op & 0xFF]) if op > 0xFF else bytes([op])


class Asm:
    def __init__(self):
        self.syms = {}
        self.pass_no = 1
        self.sizes = {}        # 行番号 -> 決定したサイズ情報（パス 1 の判断をパス 2 でも使う）
        self.out = {}          # アドレス -> バイト
        self.listing = []

    # ---- 式 ----
    def ev(self, s, lineno, allow_undef=True):
        toks = re.findall(r"\$[0-9A-Fa-f]+|%[01]+|0[xX][0-9A-Fa-f]+|\d+|'.'|[A-Za-z_.][A-Za-z_0-9.]*|<<|>>|[-+*/&|^()<>~]", s)
        if ''.join(toks).replace(' ', '') != s.replace(' ', ''):
            raise AsmError('式の解釈に失敗: %r' % s)
        self.pos = 0
        self.t = toks
        self.known = True
        self.line = lineno
        v = self.e_or()
        if self.pos != len(toks):
            raise AsmError('式の途中: %r' % s)
        return v, self.known

    def peek(self):
        return self.t[self.pos] if self.pos < len(self.t) else None

    def e_or(self):
        v = self.e_xor()
        while self.peek() == '|':
            self.pos += 1; v |= self.e_xor()
        return v

    def e_xor(self):
        v = self.e_and()
        while self.peek() == '^':
            self.pos += 1; v ^= self.e_and()
        return v

    def e_and(self):
        v = self.e_sh()
        while self.peek() == '&':
            self.pos += 1; v &= self.e_sh()
        return v

    def e_sh(self):
        v = self.e_add()
        while self.peek() in ('<<', '>>'):
            o = self.t[self.pos]; self.pos += 1; r = self.e_add()
            v = (v << r) if o == '<<' else (v >> r)
        return v

    def e_add(self):
        v = self.e_mul()
        while self.peek() in ('+', '-'):
            o = self.t[self.pos]; self.pos += 1; r = self.e_mul()
            v = v + r if o == '+' else v - r
        return v

    def e_mul(self):
        v = self.e_un()
        while self.peek() in ('*', '/'):
            o = self.t[self.pos]; self.pos += 1; r = self.e_un()
            v = v * r if o == '*' else (v // r if r else 0)
        return v

    def e_un(self):
        p = self.peek()
        if p == '-':
            self.pos += 1; return -self.e_un()
        if p == '+':
            self.pos += 1; return self.e_un()
        if p == '~':
            self.pos += 1; return ~self.e_un()
        if p == '<':
            self.pos += 1; return self.e_un() & 0xFF
        if p == '>':
            self.pos += 1; return (self.e_un() >> 8) & 0xFF
        return self.e_pr()

    def e_pr(self):
        p = self.peek()
        if p is None:
            raise AsmError('式が不完全')
        self.pos += 1
        if p == '(':
            v = self.e_or()
            if self.peek() != ')':
                raise AsmError('括弧が閉じていない')
            self.pos += 1
            return v
        if p == '*':
            return self.pc
        if p[0] == '$':
            return int(p[1:], 16)
        if p[0] == '%':
            return int(p[1:], 2)
        if p[:2] in ('0x', '0X'):
            return int(p, 16)
        if p[0] == "'":
            return ord(p[1])
        if p[0].isdigit():
            return int(p)
        name = p.upper()
        if name in self.syms:
            return self.syms[name]
        self.known = False
        if self.pass_no == 2:
            raise AsmError('未定義の記号: %s (行 %d)' % (p, self.line))
        return 0

    # ---- オペランド ----
    def idx_operand(self, op, lineno, pc_after_fn):
        """間接/インデックスのオペランドを (post byte, 追加バイト) にする。サイズはパス 1 の判断を使う"""
        s = op.strip()
        ind = 0
        if s.startswith('[') and s.endswith(']'):
            ind = 0x10; s = s[1:-1].strip()
        if ',' not in s:       # [nnnn] 拡張間接
            v, k = self.ev(s, lineno)
            return bytes([0x9F]) + bytes([(v >> 8) & 0xFF, v & 0xFF]) if ind else None
        left, right = [x.strip() for x in s.split(',', 1)]
        ru = right.upper()
        # 自動増減
        m = re.fullmatch(r'(--|-)?([XYUS])(\+\+|\+)?', ru)
        if left == '' and m:
            r = REGX[m.group(2)] << 5
            if m.group(1) == '-':   return bytes([0x80 | r | 0x02 | ind]) if not ind else None
            if m.group(1) == '--':  return bytes([0x80 | r | 0x03 | ind])
            if m.group(3) == '+':   return bytes([0x80 | r | 0x00]) if not ind else None
            if m.group(3) == '++':  return bytes([0x80 | r | 0x01 | ind])
            return bytes([0x80 | r | 0x04 | ind])
        if ru in REGX and left == '':
            return bytes([0x80 | (REGX[ru] << 5) | 0x04 | ind])
        lu = left.upper()
        if lu in ('A', 'B', 'D') and ru in REGX:
            code = {'B': 0x05, 'A': 0x06, 'D': 0x0B}[lu]
            return bytes([0x80 | (REGX[ru] << 5) | code | ind])
        pcrel = ru in ('PC', 'PCR')
        if not pcrel and ru not in REGX:
            raise AsmError('インデックス・レジスタが不正: %s' % op)
        v, known = self.ev(left, lineno)
        key = ('idx', lineno)
        if self.pass_no == 1:
            if pcrel:
                size = 16
            elif known and ind == 0 and -16 <= v <= 15:
                size = 5
            elif known and -128 <= v <= 127:
                size = 8
            else:
                size = 16
            self.sizes[key] = size
        size = self.sizes.get(key, 16)
        if pcrel:
            if size == 8:
                pass
            n_after = pc_after_fn(2 if size == 8 else 3)       # ポストバイト + オフセットの後のアドレス
            off = v - n_after
            if size == 8 and not -128 <= off <= 127:
                raise AsmError('PC 相対 8 ビット範囲外')
            if size == 8:
                return bytes([0x80 | 0x0C | ind, off & 0xFF])
            return bytes([0x80 | 0x0D | ind, (off >> 8) & 0xFF, off & 0xFF])
        r = REGX[ru] << 5
        if size == 5:
            return bytes([r | (v & 0x1F)])
        if size == 8:
            return bytes([0x80 | r | 0x08 | ind, v & 0xFF])
        return bytes([0x80 | r | 0x09 | ind, (v >> 8) & 0xFF, v & 0xFF])

    def reglist(self, s):
        m = 0
        for r in s.upper().replace(' ', '').split(','):
            if r not in PSHR:
                raise AsmError('レジスタ名が不正: %s' % r)
            m |= PSHR[r]
        return m

    # ---- 1 行 ----
    def assemble_line(self, ln, text):
        line = text.split(';', 1)[0] if "';'" not in text and '";"' not in text else text
        line = line.rstrip()
        if not line.strip():
            return
        label = None
        if not line[0].isspace():
            parts = line.split(None, 1)
            label = parts[0].rstrip(':')
            line = parts[1] if len(parts) > 1 else ''
        line = line.strip()
        if not line:
            if label:
                self.define(label, self.pc, ln)
            return
        mn, _, rest = line.partition(' ')
        mn = mn.upper(); rest = rest.strip()
        if mn == 'EQU':
            v, _k = self.ev(rest, ln)
            self.define(label, v, ln, force=True)
            return
        if label:
            self.define(label, self.pc, ln)
        start = self.pc
        data = self.encode(mn, rest, ln)
        for i, b in enumerate(data):
            self.out[(start + i) & 0xFFFF] = b
        self.pc = (self.pc + len(data)) & 0xFFFF
        if self.pass_no == 2 and data:
            self.listing.append('%04X  %-14s %s' % (start, data.hex().upper()[:14], text.rstrip()))

    def define(self, name, v, ln, force=False):
        n = name.upper()
        if self.pass_no == 1:
            if n in self.syms and not force:
                raise AsmError('記号の二重定義: %s (行 %d)' % (name, ln))
            self.syms[n] = v
        else:
            if n in self.syms and self.syms[n] != v:
                raise AsmError('パス間で値が変わった: %s (行 %d)' % (name, ln))

    def encode(self, mn, rest, ln):
        if mn == 'ORG':
            v, _k = self.ev(rest, ln); self.pc = v & 0xFFFF; return b''
        if mn == 'END':
            return b''
        if mn == 'RMB':
            v, _k = self.ev(rest, ln); return bytes(v)
        if mn in ('FCB', 'FDB'):
            out = bytearray()
            for e in self.split_args(rest):
                v, _k = self.ev(e, ln)
                if mn == 'FCB': out.append(v & 0xFF)
                else: out += bytes([(v >> 8) & 0xFF, v & 0xFF])
            return bytes(out)
        if mn in ('FCC', 'FCZ'):
            m = re.fullmatch(r'"(.*)"|\'(.*)\'', rest)
            if not m:
                raise AsmError('文字列が不正')
            b = (m.group(1) if m.group(1) is not None else m.group(2)).encode('ascii')
            return b + (b'\0' if mn == 'FCZ' else b'')
        if mn in INH:
            return emit_op(INH[mn])
        if mn in ('ANDCC', 'ORCC', 'CWAI'):
            if not rest.startswith('#'):
                raise AsmError('即値が必要')
            v, _k = self.ev(rest[1:], ln)
            return bytes([{'ANDCC': 0x1C, 'ORCC': 0x1A, 'CWAI': 0x3C}[mn], v & 0xFF])
        if mn in ('TFR', 'EXG'):
            a, b = [x.strip().upper() for x in rest.split(',')]
            return bytes([0x1F if mn == 'TFR' else 0x1E, (TFRR[a] << 4) | TFRR[b]])
        if mn in ('PSHS', 'PULS', 'PSHU', 'PULU'):
            m = self.reglist(rest)
            if mn in ('PSHU', 'PULU') and 'U' in rest.upper().replace(' ', '').split(','):
                raise AsmError('PSHU に U は使えない')
            if mn in ('PSHS', 'PULS') and 'S' in rest.upper().replace(' ', '').split(','):
                raise AsmError('PSHS に S は使えない')
            return bytes([{'PSHS': 0x34, 'PULS': 0x35, 'PSHU': 0x36, 'PULU': 0x37}[mn], m])
        if mn in ('LEAX', 'LEAY', 'LEAS', 'LEAU'):
            op = {'LEAX': 0x30, 'LEAY': 0x31, 'LEAS': 0x32, 'LEAU': 0x33}[mn]
            return bytes([op]) + self.idx_bytes(rest, ln, 1)
        # 分岐
        if mn in BR:
            v, _k = self.ev(rest, ln)
            off = v - (self.pc + 2)
            if self.pass_no == 2 and not -128 <= off <= 127:
                raise AsmError('短い分岐が範囲外 (行 %d): %+d' % (ln, off))
            return bytes([0x20 | BR[mn], off & 0xFF])
        if mn == 'BSR':
            v, _k = self.ev(rest, ln); off = v - (self.pc + 2)
            if self.pass_no == 2 and not -128 <= off <= 127:
                raise AsmError('BSR が範囲外 (行 %d)' % ln)
            return bytes([0x8D, off & 0xFF])
        if mn in ('LBRA', 'LBSR'):
            v, _k = self.ev(rest, ln); off = v - (self.pc + 3)
            return bytes([0x16 if mn == 'LBRA' else 0x17, (off >> 8) & 0xFF, off & 0xFF])
        if mn.startswith('LB') and mn[1:] in BR:
            v, _k = self.ev(rest, ln); off = v - (self.pc + 4)
            return bytes([0x10, 0x20 | BR[mn[1:]], (off >> 8) & 0xFF, off & 0xFF])
        # A/B 付きの単独操作（NEGA, CLRB など）
        if len(mn) > 1 and mn[-1] in 'AB' and mn[:-1] in RMW and mn[:-1] != 'JMP' and rest == '':
            return bytes([(0x40 if mn[-1] == 'A' else 0x50) | RMW[mn[:-1]]])
        # メモリ RMW
        if mn in RMW:
            return self.mem_op(RMW[mn], rest, ln, (0x00, 0x60, 0x70), 0)
        # 8 ビット A/B
        if len(mn) > 1 and mn[-1] in 'AB' and mn[:-1] in AB8:
            return self.ab8(mn, rest, ln)
        if mn in ('LDA', 'LDB', 'STA', 'STB', 'ORA', 'ORB'):
            return self.ab8(mn, rest, ln)
        if mn in W16:
            return self.w16(mn, rest, ln)
        raise AsmError('未知の命令: %s (行 %d)' % (mn, ln))

    def split_args(self, s):
        out, depth, cur = [], 0, ''
        for ch in s:
            if ch == ',' and depth == 0:
                out.append(cur.strip()); cur = ''
            else:
                if ch in '([': depth += 1
                if ch in ')]': depth -= 1
                cur += ch
        if cur.strip():
            out.append(cur.strip())
        return out

    def idx_bytes(self, rest, ln, prefix_len):
        def pc_after(n):
            return self.pc + prefix_len + n
        r = self.idx_operand(rest, ln, pc_after)
        if r is None:
            raise AsmError('インデックス指定が不正: %s (行 %d)' % (rest, ln))
        return r

    def ab8(self, mn, rest, ln):
        base = mn[:-1]; side = mn[-1]
        if mn in ('LDA', 'LDB', 'STA', 'STB', 'ORA', 'ORB'):
            if mn.startswith('OR'):
                base = 'OR'; side = mn[-1]
            else:
                base = mn[:-1]; side = mn[-1]
        lo = AB8[base]
        off = 0x00 if side == 'A' else 0x40
        if rest.startswith('#'):
            if base == 'ST':
                raise AsmError('ST に即値は使えない')
            v, _k = self.ev(rest[1:], ln)
            return bytes([0x80 + off + lo, v & 0xFF])
        return self.memmode(rest, ln, [0x90 + off + lo, 0xA0 + off + lo, 0xB0 + off + lo], b'')

    def w16(self, mn, rest, ln):
        pfx, base, lo, immok = W16[mn]
        p = emit_op(pfx) if pfx else b''
        if rest.startswith('#'):
            if not immok:
                raise AsmError('%s に即値は使えない' % mn)
            v, _k = self.ev(rest[1:], ln)
            return p + bytes([base + lo, (v >> 8) & 0xFF, v & 0xFF])
        return self.memmode(rest, ln, [base + 0x10 + lo, base + 0x20 + lo, base + 0x30 + lo], p)

    def mem_op(self, lo, rest, ln, bases, prefix):
        return self.memmode(rest, ln, [bases[0] | lo, bases[1] | lo, bases[2] | lo], b'')

    def memmode(self, rest, ln, ops, pfx):
        d, i, e = ops
        if rest.startswith('<'):
            v, _k = self.ev(rest[1:], ln)
            return pfx + bytes([d, v & 0xFF])
        if rest.startswith('>'):
            rest = rest[1:]
            v, _k = self.ev(rest, ln)
            return pfx + bytes([e, (v >> 8) & 0xFF, v & 0xFF])
        if ',' in rest or rest.startswith('['):
            if rest.startswith('[') and ',' not in rest:       # [nnnn]
                v, _k = self.ev(rest[1:-1], ln)
                return pfx + bytes([i, 0x9F, (v >> 8) & 0xFF, v & 0xFF])
            def pc_after(n):
                return self.pc + len(pfx) + 1 + n
            r = self.idx_operand(rest, ln, pc_after)
            return pfx + bytes([i]) + r
        v, _k = self.ev(rest, ln)
        return pfx + bytes([e, (v >> 8) & 0xFF, v & 0xFF])

    def run(self, src, base=None):
        lines = src.splitlines()
        for p in (1, 2):
            self.pass_no = p
            self.pc = 0
            self.out = {}
            self.listing = []
            for n, t in enumerate(lines, 1):
                try:
                    self.assemble_line(n, t)
                except AsmError as e:
                    raise AsmError('%s  [%d: %s]' % (e, n, t.strip()))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('src'); ap.add_argument('-o', required=True)
    ap.add_argument('--base', default='0'); ap.add_argument('--size', default='0'); ap.add_argument('--fill', default='0xFF')
    ap.add_argument('-l'); ap.add_argument('-s')
    a = ap.parse_args()
    asm = Asm()
    asm.run(open(a.src, encoding='utf-8').read())
    addrs = sorted(asm.out)
    base = int(a.base, 0); size = int(a.size, 0) or (addrs[-1] - base + 1)
    img = bytearray([int(a.fill, 0)]) * size
    for ad, b in asm.out.items():
        if not base <= ad < base + size:
            raise SystemExit('範囲外のアドレス $%04X (base $%04X size %d)' % (ad, base, size))
        img[ad - base] = b
    open(a.o, 'wb').write(img)
    if a.l:
        open(a.l, 'w', encoding='utf-8').write('\n'.join(asm.listing) + '\n')
    if a.s:
        open(a.s, 'w', encoding='utf-8').write(''.join('%04X %s\n' % (v & 0xFFFF, k) for k, v in sorted(asm.syms.items(), key=lambda kv: kv[1])))
    print('as09 v0.1: %d bytes used, 先頭 $%04X 末尾 $%04X' % (len(asm.out), addrs[0], addrs[-1]), file=sys.stderr)


if __name__ == '__main__':
    main()
