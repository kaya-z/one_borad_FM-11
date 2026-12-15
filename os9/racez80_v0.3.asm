; racez80_v0.3.asm  版: 0.3（v0.2 から: 起動時に S2M[0] = 0 を書き、6809 に「準備完了」を鳴らす。前回の行数が残っていた）
; racez80_v0.2.asm  版: 0.2（v0.1 から: RK を 0316H から 0318H へ。ACC（2 バイト、0315H-0316H）と重なって、行数が壊れていた）
; racez80_v0.1.asm  版: 0.1  作成: 2026-12-13  FM-11 の race: Z80 が画面の上半分（真ん中から上へ 50 行）を計算する（duoz80 から）
; duoz80_v0.1.asm  版: 0.1  作成: 2026-12-13  FM-11 版: Z80 の I/O ポートを FM-11 のボード（fm11_z80bd）に合わせた（ack = OUT (00)、6809 を呼ぶ = OUT (01)、M2S = IN (04)）
; SPDX-License-Identifier: MIT
; duoz80.asm - the Z80 worker of the OS-9 command `duo` (Mandelbrot on both CPUs of 摩天楼), assembled with tools/z80asm.py
; Protocol (the doorbell of os9/sub/sumz80.py): after the start it rings the 6809 ("ready") and halts.
; Then, for each row the 6809 gives it (M2S[0] = 0..24, doorbell = interrupt, IM 1): computes the 79 characters of the row into the shared RAM
; at 0200h and rings the 6809 again.  Fixed point with 8 fraction bits (Q8), the same arithmetic as the 6809 part (duo.asm):
;   ca = x*12 (x = -39..39)   cb = y*21 (y = -12..12)   a,b := a*a-b*b+ca, 2*a*b+cb   escape when a*a+b*b > 4
; The characters are "0123456789ABCDEF " [iteration count].  The code is original.
OUTB    EQU     0200H
CA      EQU     0300H
CB      EQU     0302H
AA      EQU     0304H
BB      EQU     0306H
A2      EQU     0308H
B2      EQU     030AH
OP      EQU     030CH
RK      EQU     0318H          ; v0.2: was 0316H, which overlapped the 2-byte ACC (0315H-0316H)
XC      EQU     030EH
IT      EQU     030FH
SGN     EQU     0310H
PH      EQU     0311H
PL      EQU     0312H
QH      EQU     0313H
QL      EQU     0314H
ACC     EQU     0315H
        ORG     0
        LD      SP,4000H
        XOR     A
        OUT     (00H),A
        LD      (RK),A          ; v0.3: S2M[0] = 0 and ring the 6809 ("ready"); the old count of the last run is cleared
        OUT     (08H),A
        OUT     (01H),A          ; row k = 0..49 (k = 0 is next to the middle, going up)
        LD      HL,4000H
        LD      (OP),HL
ROWLP:  LD      A,(RK)          ; cb = -(k*6+3)
        LD      L,A
        LD      H,0
        LD      D,H
        LD      E,L
        ADD     HL,HL           ; 2k
        ADD     HL,DE           ; 3k
        ADD     HL,HL           ; 6k
        LD      DE,3
        ADD     HL,DE
        LD      A,L
        CPL
        LD      L,A
        LD      A,H
        CPL
        LD      H,A
        INC     HL
        LD      (CB),HL
        LD      HL,-560         ; ca = -560 + 5*x
        LD      (CA),HL
        LD      A,160
        LD      (XC),A
PIX:    LD      HL,(CA)
        LD      (AA),HL
        CALL    SQ
        LD      (A2),HL
        LD      HL,(CB)
        LD      (BB),HL
        CALL    SQ
        LD      (B2),HL
        XOR     A
        LD      (IT),A
ITER:   LD      HL,(A2)         ; t = a2 - b2 + ca
        LD      DE,(B2)
        OR      A
        SBC     HL,DE
        LD      DE,(CA)
        ADD     HL,DE
        PUSH    HL
        LD      HL,(AA)         ; b = 2*a*b + cb
        LD      DE,(BB)
        CALL    MULQ
        ADD     HL,HL
        LD      DE,(CB)
        ADD     HL,DE
        LD      (BB),HL
        POP     HL
        LD      (AA),HL         ; a = t
        CALL    SQ
        LD      (A2),HL
        LD      HL,(BB)
        CALL    SQ
        LD      (B2),HL
        LD      HL,(A2)
        LD      DE,(B2)
        ADD     HL,DE
        LD      DE,1025         ; a*a+b*b > 4  (4 = 1024 in Q8)
        OR      A
        SBC     HL,DE
        JR      NC,ESC
        LD      A,(IT)
        INC     A
        LD      (IT),A
        CP      16
        JR      C,ITER
ESC:    LD      A,(IT)          ; colour: 16 -> 0 (inside), else 1 + it/2 (at most 7)
        CP      16
        JR      NZ,COL
        XOR     A
        JR      PUT
COL:    SRL     A
        INC     A
        CP      8
        JR      C,PUT
        LD      A,7
PUT:    LD      HL,(OP)
        LD      (HL),A
        INC     HL
        LD      (OP),HL
        LD      HL,(CA)
        LD      DE,5
        ADD     HL,DE
        LD      (CA),HL
        LD      A,(XC)
        DEC     A
        LD      (XC),A
        JP      NZ,PIX
        LD      A,(RK)          ; the row is done: tell the 6809 the number of rows (S2M[0])
        INC     A
        LD      (RK),A
        OUT     (08H),A
        CP      50
        JP      NZ,ROWLP
        OUT     (01H),A         ; all done: doorbell
DONE:   HALT
        JR      DONE

; HL = HL*HL (Q8)
SQ:     LD      D,H
        LD      E,L
        ; fall into MULQ
; HL = HL*DE >> 8 (signed Q8, |values| < 4096)
MULQ:   LD      A,H
        XOR     D
        AND     80H
        LD      (SGN),A
        BIT     7,H
        JR      Z,P1
        LD      A,L
        CPL
        LD      L,A
        LD      A,H
        CPL
        LD      H,A
        INC     HL
P1:     BIT     7,D
        JR      Z,P2
        LD      A,E
        CPL
        LD      E,A
        LD      A,D
        CPL
        LD      D,A
        INC     DE
P2:     LD      A,H
        LD      (PH),A
        LD      A,L
        LD      (PL),A
        LD      A,D
        LD      (QH),A
        LD      A,E
        LD      (QL),A
        LD      A,(QL)          ; pl*ql >> 8
        LD      E,A
        LD      A,(PL)
        CALL    MUL8
        LD      L,H
        LD      H,0
        LD      (ACC),HL
        LD      A,(QL)          ; + ph*ql
        LD      E,A
        LD      A,(PH)
        CALL    MUL8
        LD      DE,(ACC)
        ADD     HL,DE
        LD      (ACC),HL
        LD      A,(QH)          ; + pl*qh
        LD      E,A
        LD      A,(PL)
        CALL    MUL8
        LD      DE,(ACC)
        ADD     HL,DE
        LD      (ACC),HL
        LD      A,(QH)          ; + (ph*qh << 8)
        LD      E,A
        LD      A,(PH)
        CALL    MUL8
        LD      H,L
        LD      L,0
        LD      DE,(ACC)
        ADD     HL,DE
        LD      A,(SGN)
        OR      A
        RET     Z
        LD      A,L
        CPL
        LD      L,A
        LD      A,H
        CPL
        LD      H,A
        INC     HL
        RET

; HL = A*E (unsigned 8 x 8)
MUL8:   LD      HL,0
        LD      D,0
        LD      B,8
M8L:    ADD     HL,HL
        RLCA
        JR      NC,M8N
        ADD     HL,DE
M8N:    DJNZ    M8L
        RET
