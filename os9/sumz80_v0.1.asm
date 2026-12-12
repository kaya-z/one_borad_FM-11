; sumz80_v0.1.asm  版: 0.1  作成: 2026-12-12  ライセンス: MIT
; xrun の試験用 Z80 プログラム（Z80 ボード案 Z2 のポート）。起動後 6809 へ「ready」のドアベルを鳴らし、
; 6809 のドアベル（INT、IM 1）を待ち、M2S0 の n から 1+2+..+n を求めて S2M0（下位）・S2M1（上位）に入れ、6809 へ鳴らす。
; ポート: $00 書き = m2s_pend を消す、$01 書き = 6809 へドアベル、$04 読み = M2S0、$08/$09 書き = S2M0/S2M1
        ORG     0000H
        LD      SP,4000H
        IM      1
        EI
        XOR     A
        OUT     (01H),A         ; ready
LOOP:   HALT
        JR      LOOP
        ORG     0038H
        PUSH    AF
        PUSH    BC
        PUSH    HL
        IN      A,(04H)         ; n
        LD      C,A
        LD      HL,0
        LD      B,0
        OR      A
        JR      Z,DONE
SUM:    ADD     HL,BC
        DEC     C
        JR      NZ,SUM
DONE:   LD      A,L
        OUT     (08H),A
        LD      A,H
        OUT     (09H),A
        XOR     A
        OUT     (00H),A         ; ack
        OUT     (01H),A         ; 6809 へ
        POP     HL
        POP     BC
        POP     AF
        EI
        RETI
        END
