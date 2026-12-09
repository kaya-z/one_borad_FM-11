; irqtest_v0.1.asm  版: 0.1  作成: 2026-12-06  ライセンス: MIT
; PTM タイマ 1 の割り込みが $FD02 マスク → $FD03 → メイン CPU の IRQ へ届くことを確認する。ブート ROM 領域($5000)に置く。
; 結果: $0010 = ISR 実行回数（3 以上）、$0011 = $A5（完了）、$0012 = ISR 内で読んだ $FD03（$01）、$0013 = $FD03 のマスクなし時の値（0）。終了時 $0400 へ。
        ORG  $5000
START   LDS  #$0FFF
        LDX  #ISR
        STX  $FFF8          ; IRQ ベクタ
        CLR  $0010
        CLR  $0011
        LDA  #$01
        STA  $FD39          ; CR2 = 1 → $FD38 は CR1
        LDA  #$C0
        STA  $FD38          ; 割り込み許可、出力許可、外部クロック、16 ビット、連続
        LDD  #$0002
        STD  $FD3A          ; ラッチ = 2（3 ティックごと）
        LDA  #$00
        STA  $FD02          ; PTM 割り込みはマスク中
        LDA  #$FF
W0      DECA
        BNE  W0
        LDB  $FD03
        STB  $0013          ; マスク中は 0 のはず
        LDA  #$10
        STA  $FD02          ; PTM 割り込みを許可
        ANDCC #$EF          ; I フラグ解除
WAIT    LDA  $0010
        CMPA #3
        BLO  WAIT
        ORCC #$10
        LDA  #$A5
        STA  $0011
        JMP  $0400
ISR     LDA  $FD03
        STA  $0012
        LDA  $FD39          ; ステータス読み出し
        LDA  $FD3B          ; カウンタ読み出し → フラグ消去
        INC  $0010
        RTI
        ORG  $5FFE
        FCB  $50,$00
