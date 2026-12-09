; mainio_v0.1.asm  版: 0.1  作成: 2026-12-06  ライセンス: MIT
; メイン CPU 側の RS232C（i8251 $FD06/$FD07）とキーボード直結（$FD02 bit7、$FD00/$FD01、$FD03 bit6）の試験。ブート ROM 位置（$5000）に置く。
; 結果: $0300 = 受信データ、$0301 = 受信後のステータス、$0302 = ch1 スタブ読み、$0310-$0313 = キー（$FD00,$FD01）x2、$0320 = $A5（完了）
        ORG  $5000
START   LDS  #$0FFF
        LDA  #$4E
        STA  $FD07          ; モード（x16、8N1）
        LDA  #$37
        STA  $FD07          ; コマンド
        LDA  #$48
        STA  $FD06          ; 'H' を送信
RW      LDA  $FD07
        ANDA #$02
        BEQ  RW             ; RxRDY 待ち
        LDA  $FD07
        STA  $0301
        LDA  $FD06
        STA  $0300
        LDA  $FD24
        STA  $0302          ; ch1 スタブ
        ; ---- サブがキー 2 つを読み終えるのを待つ（共有 RAM $FC9F = $9F9F）----
SW      LDA  $FC9F
        CMPA #$AA
        BNE  SW
        LDA  #$80
        STA  $FD02          ; キーボードをメイン直結へ
KW1     LDA  $FD03
        ANDA #$40
        BEQ  KW1
        LDA  $FD00
        STA  $0310
        LDA  $FD01
        STA  $0311
KW2     LDA  $FD03
        ANDA #$40
        BEQ  KW2
        LDA  $FD00
        STA  $0312
        LDA  $FD01
        STA  $0313
        LDA  #$A5
        STA  $0320
DONE    BRA  DONE
        ORG  $5FFE
        FDB  START
