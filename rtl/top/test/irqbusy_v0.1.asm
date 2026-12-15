* irqbusy_v0.1.asm  版: 0.1  作成: 2026-12-13  ライセンス: MIT
* OS-9 のユーザー・モードで時計が止まる不具合の切り分け（CPU 単体の挙動）。RS-232C ch0 ループバックで結果を出す。
* PTM タイマ 1 の IRQ を出し続け、次の 3 通りの忙しいループ（LEAX -1,X / BNE）の間に、ISR が何回入るかを数える。
*   1: ANDCC #$AF のあとループ。  2: CC=$D0 の RTI でループへ入り、ANDCC #$AF。  3: CC=$80 の RTI（E のみ）でループへ。
* 出力: $A3（開始）、各試験ごとに ISR 回数（上位・下位）と $FD03。最後に $5A。
         org   $5000
start    orcc  #$50
         lds   #$0F00
         ldx   #isr
         stx   $FFF8
         clra
         sta   $FD07
         sta   $FD07
         sta   $FD07
         lda   #$40
         sta   $FD07
         lda   #$4E
         sta   $FD07
         lda   #$37
         sta   $FD07
         lda   $FD06
         lda   #$A3
         lbsr  put
         lda   #$01
         sta   $FD39
         lda   #$C0
         sta   $FD38
         ldd   #$0040
         std   $FD3A
         lda   #$10
         sta   $FD02
* 試験 1
         ldd   #0
         std   $0010
         andcc #$AF
         lbsr  busy
         orcc  #$50
         lbsr  rep
* 試験 2: CC=$D0 の全レジスタ・フレームで RTI
         ldd   #0
         std   $0010
         leas  -12,s
         lda   #$D0
         sta   0,s
         ldd   #t2
         std   10,s
         rti
t2       andcc #$AF
         lbsr  busy
         orcc  #$50
         lbsr  rep
* 試験 3: CC=$80
         ldd   #0
         std   $0010
         leas  -12,s
         lda   #$80
         sta   0,s
         ldd   #t3
         std   10,s
         rti
t3       lbsr  busy
         orcc  #$50
         lbsr  rep
         lda   #$5A
         lbsr  put
done     bra   done
busy     lda   #4
         sta   $0012
bl       ldx   #0
bi       leax  -1,x
         bne   bi
         dec   $0012
         bne   bl
         rts
rep      lda   $0010
         lbsr  put
         lda   $0011
         lbsr  put
         lda   $FD03
         lbsr  put
         rts
isr      lda   $FD39
         lda   $FD3B
         ldd   $0010
         addd  #1
         std   $0010
         rti
put      ldb   $FD07
         bitb  #1
         beq   put
         sta   $FD06
         rts
         org   $5FF8
         fdb   isr                   IRQ（ブート ROM 期間はベクタを ROM から読む場合に備える）
         org   $5FFE
         fdb   $5000
