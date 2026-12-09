; subvram_v0.1.asm  版: 0.1  作成: 2026-12-06  ライセンス: MIT
; サブ CPU の VRAM 窓（$0000-$7FFF）の試験。サブ ROM2（$C000）に置く。結果はサブ側の共有 RAM $9F80-$9F86 とメイン側から見る SDRAM の VRAM。
        ORG  $C000
START   LDS  #$9E00
        CLR  $AFE3          ; GVUpg = 0
        CLR  $AFE8
        CLR  $AFE9          ; GVUad = 0
        LDA  #$07           ; 3 プレーンすべて書き込み
        STA  $AFE1
        LDA  #$A5
        STA  $0000
        LDA  #$5A
        STA  $0001
        LDA  #$02           ; プレーン 1 のみ書き込み、他は保持なし → ゼロ
        STA  $AFE1
        LDA  #$3C
        STA  $0000
        LDA  #$2A           ; プレーン 1 書き込み、プレーン 0・2 は保持
        STA  $AFE1
        LDA  #$F0
        STA  $0001
        LDA  #$00           ; 読み出しプレーン 0
        STA  $AFE1
        LDA  $0000
        STA  $9F80
        LDA  $0001
        STA  $9F81
        LDA  #$40           ; プレーン 1
        STA  $AFE1
        LDA  $0000
        STA  $9F82
        LDA  $0001
        STA  $9F83
        LDA  #$80           ; プレーン 2
        STA  $AFE1
        LDA  $0000
        STA  $9F84
        LDA  $0001
        STA  $9F85
        LDA  #$08           ; GVUpg = 1
        STA  $AFE3
        LDA  #$01
        STA  $AFE8
        LDA  #$00
        STA  $AFE9          ; GVUad = $0100
        LDA  #$07
        STA  $AFE1
        LDA  #$11
        STA  $0000          ; ワード $4000 + $0100
        LDA  #$22
        STA  $7FFF          ; ワード $4000 + ($0100 + $7FFF) & $7FFF = $40FF
        LDA  #$AA
        STA  $9F86          ; 完了
DONE    BRA  DONE
        ORG  $FFFE
        FDB  START
