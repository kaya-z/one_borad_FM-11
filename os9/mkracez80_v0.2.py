#!/usr/bin/env python3
# mkracez80_v0.2.py  版: 0.2（v0.1 から: racez80_v0.2.asm を使う）  作成: 2026-12-13（Matenro os9/duo/mkduoz80.py、MIT、から）版: 0.1  作成: 2026-12-13（Matenro os9/duo/mkduoz80.py、MIT、から）
# SPDX-License-Identifier: MIT
"""Assemble the Z80 worker of `duo` and write it as a09 `fcb` data (included by duo.asm).

  python3 os9/duo/mkduoz80.py OUT.inc
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
import importlib.util
sp = importlib.util.spec_from_file_location('z80asm', os.path.join(HERE, '..', 'tools', 'z80asm_v0.1.py')); z80asm = importlib.util.module_from_spec(sp); sp.loader.exec_module(z80asm)


def main():
    base, data = z80asm.assemble(open(os.path.join(HERE, 'racez80_v0.2.asm'), encoding='utf-8').read())
    assert base == 0, hex(base)
    lines = ['racez80  equ *']
    for i in range(0, len(data), 16):
        lines.append('         fcb ' + ','.join('$%02X' % b for b in data[i:i + 16]))
    lines.append('racez80n equ *-racez80')
    open(sys.argv[1], 'w').write('\n'.join(lines) + '\n')


if __name__ == '__main__':
    main()
