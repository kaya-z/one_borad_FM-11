* SPDX-License-Identifier: MIT
* gtest_v0.1.asm  版: 0.1  作成: 2026-12-13
* gtest - メイン CPU（OS-9 のユーザー・モード）から、サブシステムのコマンドで画面に描く試験
*   手順は BOOT.ROM と同じ: $FD05 bit7 = 0 を待つ、$80 を書く（HALT）、bit7 = 1 を待つ、
*   $FC80- にコマンドを書く、0 を書く（解除）。コマンドは PUT BLOCK 1 ($1C)、PUT BLOCK 2 ($1E)。
*   行 Y=10: PUT BLOCK 2、バンクごと（3 バイトずつ）。行 Y=14: PUT BLOCK 2、バイトごとに交互。
*   行 Y=18: PUT BLOCK 1（色 5）。24 画素の幅。色は x/3（0-7）のはず。
         nam   gtest
         ttl   sub system draw test
         ifp1
         use   defsfile_v0.1
         endc
tylg     set   Prgrm+Objct
atrv     set   ReEnt+rev
rev      set   $00
         mod   eom,name,tylg,atrv,start,size
         org   0
         rmb   200
size     equ   .
name     fcs   /gtest/
         fcb   1
* 色 0-7 の 3 画素ずつ（24 画素）。プレーン b0、b1、b2（色の bit0、1、2）
cmdA     fcb   0,0,$1E,0,0,0,40,0,23,0,40,0,0,9
         fcb   $1C,$71,$C7,$03,$F0,$3F,$00,$0F,$FF
         fcb   $1C,$71,$C7,$03,$F0,$3F,$00,$0F,$FF
cmdAe    equ   *
cmdB     fcb   0,0,$1E,0,0,0,50,0,23,0,50,0,0,9
         fcb   $1C,$03,$00,$71,$F0,$0F,$C7,$3F,$FF
cmdBe    equ   *
cmdC     fcb   0,0,$1C,0,0,0,60,0,23,0,60,5,0,3
         fcb   $FF,$FF,$FF
cmdCe    equ   *
start    leax  cmdA,pcr
         ldb   #cmdAe-cmdA-9
         lbsr  send
         leax  cmdB,pcr
         ldb   #cmdBe-cmdB
         lbsr  send
         leax  cmdC,pcr
         ldb   #cmdCe-cmdC
         lbsr  send
         lbsr  wready
         clrb
         os9   F$Exit
* X = コマンド、B = 長さ
send     pshs  b,x
         lbsr  wready
         lda   #$80
         sta   $FD05
sd1      lda   $FD05
         bpl   sd1
         ldb   ,s
         ldx   1,s
         ldy   #$FC80
sd2      lda   ,x+
         sta   ,y+
         decb
         bne   sd2
         clr   $FD05
         puls  b,x,pc
wready   lda   $FD05
         bmi   wready
         rts
         emod
eom      equ   *
         end
