********************************************************************
* ptmprobe_v0.1.asm  版: 0.1  作成: 2026-12-13  ライセンス: MIT
* ptmprobe - PTM（MC6840、$FD38-$FD3F）をユーザー・モードで触れるかの試験（FM-11 AD2+ ワンボード、OS-9 Level 2）
*   タイマ 2（OS-9 の時計はタイマ 3 を使う）を、外部クロック（19.2 kHz）・16 ビット・連続・割り込み無しで 0xFFFF から走らせ、
*   1 tick（F$Sleep 1）おきに 6 回、状態($FD39)・タイマ 2・タイマ 3 の値を表示する。
*   表示: S=xx T2=xxxx T3=xxxx   タイマ 2 が 19.2kHz で減るなら tick あたり 192（10 ms）前後減る
* 注意: タイマ 3 には書かない（OS-9 の時計）。CR2 の bit0 は 0 のまま（$FD38 への書き込みは CR3 のまま）。
********************************************************************
         nam   ptmprobe
         ttl   PTM probe
         ifp1
         use   defsfile_v0.1
         endc
tylg     set   Prgrm+Objct
atrv     set   ReEnt+rev
rev      set   $00
edition  set   1
         mod   eom,name,tylg,atrv,start,size
         org   0
cnt      rmb   1
out      rmb   40
         rmb   200
size     equ   .
name     fcs   /ptmprobe/
         fcb   edition
start    clr   $FD39                 CR2 = 0（外部クロック、16 ビット、連続、割り込み無し、出力無し）
         ldd   #$FFFF
         std   $FD3C                 タイマ 2 のラッチ = $FFFF（MSB の次に LSB を書くとカウンタへ読み込む）
         lda   #6
         sta   cnt,u
lp       leay  out,u
         lda   #'S'
         sta   ,y+
         lda   #'='
         sta   ,y+
         lda   $FD39
         lbsr  hex2
         lda   #' '
         sta   ,y+
         lda   #'T'
         sta   ,y+
         lda   #'2'
         sta   ,y+
         lda   #'='
         sta   ,y+
         ldd   $FD3C
         lbsr  hex4
         lda   #' '
         sta   ,y+
         lda   #'T'
         sta   ,y+
         lda   #'3'
         sta   ,y+
         lda   #'='
         sta   ,y+
         ldd   $FD3E
         lbsr  hex4
         lda   #C$CR
         sta   ,y+
         leax  out,u
         lda   #1
         ldy   #40
         os9   I$WritLn
         ldx   #1
         os9   F$Sleep
         dec   cnt,u
         bne   lp
         clrb
         os9   F$Exit
hex4     pshs  b
         bsr   hex2
         puls  a
hex2     pshs  a
         lsra
         lsra
         lsra
         lsra
         bsr   hd
         puls  a
         anda  #$0F
hd       adda  #'0'
         cmpa  #'9'
         bls   hd1
         adda  #7
hd1      sta   ,y+
         rts
         emod
eom      equ   *
