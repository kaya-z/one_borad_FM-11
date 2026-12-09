; hdtest_v0.1.asm  版: 0.1  作成: 2026-12-06  ライセンス: MIT
; MDC(HD0) の読み出し/書き込み/読み戻しを、実 CPU(mc6809u) + DMAC ch2 + fm11_mdc で行う試験プログラム。ブート ROM 領域($5000)に置く。
; 結果: $0300=読み出しの結果 10 バイト、$0320=書き込み、$0340=読み戻し。終了時 $0400 に $A5。
        ORG  $5000
START   LDS  #$0FFF
        LDA  #$E4
        STA  $FDC2          ; MDC 制御（tb_sys_blk と同じ）
        ; ---- 書き込み用データを $2800 に作る（256 バイト、(i*5+$11)&$FF）----
        LDX  #$2800
        LDA  #$11
FILL    STA  ,X+
        ADDA #5
        CMPX #$2900
        BNE  FILL
        ; ---- 1. 読み出し: CHR(0,1,8) 2 セクタ -> $2000 ----
        LDX  #$2000
        LDY  #512
        LDA  #$04
        JSR  DMASET
        LDX  #PRD
        LDY  #$0300
        LDA  #$22
        JSR  MDCCMD
        ; ---- 2. 書き込み: CHR(0,2,3) 1 セクタ <- $2800 ----
        LDX  #$2800
        LDY  #256
        LDA  #$05
        JSR  DMASET
        LDX  #PWR
        LDY  #$0320
        LDA  #$23
        JSR  MDCCMD
        ; ---- 3. 読み戻し -> $2C00 ----
        LDX  #$2C00
        LDY  #256
        LDA  #$04
        JSR  DMASET
        LDX  #PWR
        LDY  #$0340
        LDA  #$22
        JSR  MDCCMD
        LDA  #$A5
        STA  $0400
HALT    BRA  HALT

; DMAC ch2: X = アドレス、Y = バイト数、A = モード
DMASET  CLR  $FD96
        STA  $FD52
        PSHS A
        TFR  X,D
        STA  $FD48
        STB  $FD49
        TFR  Y,D
        STA  $FD4A
        STB  $FD4B
        PULS A,PC

; MDC コマンド: A = コマンド、X = パラメータ 8 バイト、Y = 結果の格納先
MDCCMD  PSHS A
W1      LDA  $FDC0
        BPL  W1             ; bit7 = READY
        PULS A
        STA  $FDC0
PL      LDA  $FDC0
        BITA #$20
        BEQ  PDONE
        BITA #$01
        BEQ  PL
        LDA  ,X+
        STA  $FDC1
        BRA  PL
PDONE   LDA  $FDC0
        BITA #$40
        BEQ  PDONE
RL      LDA  $FDC0
        BITA #$40
        BEQ  RFIN
        BITA #$01
        BEQ  RL
        LDA  $FDC1
        STA  ,Y+
        BRA  RL
RFIN    RTS

PRD     FCB  $00,$00,$00,$00,$01,$08,$02,$00
PWR     FCB  $00,$00,$00,$00,$02,$03,$01,$00
