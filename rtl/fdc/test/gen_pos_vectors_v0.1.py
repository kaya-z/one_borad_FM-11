#!/usr/bin/env python3
# gen_pos_vectors_v0.1.py  版: 0.1  作成: 2026-12-06  ライセンス: MIT
# エミュレータ MainCpu.cpp の展開と同じ方法（トラック→面→セクタの順に累積）で位置を数え、試験ベクタ（track side sector offset len128）を出力する。
pos = 0
for t in range(77):
    for h in range(2):
        for s in range(1, 27):
            size = 128 if (t == 0 and h == 0) else 256
            print(t, h, s, pos, 1 if size == 128 else 0)
            pos += size
import sys; print('total', pos, file=sys.stderr)
