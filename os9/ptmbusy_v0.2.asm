********************************************************************
* ptmbusy_v0.2.asm  版: 0.2（v0.1 から: 分→秒の掛け算の後の clra を削除。上位バイトが消え、秒が違った） / 旧 0.1  作成: 2026-12-13  ライセンス: MIT
* ptmbusy - CPU が忙しいとき、OS-9 の時計が遅れるかの試験
*   PTM タイマ 2（19.2kHz）を忙しいループで読み、1 周（3.4133 秒）を 10 回数える
*   = 実時間で 34.13 秒。その間の F$Time（分・秒）の進みを秒で表示する
*   表示: wraps=10 hw=34.1s F$Time=NN s（NN が 34 前後なら遅れていない）
********************************************************************
         nam   ptmbusy
         ttl   PTM busy probe
         ifp1
         use   defsfile_v0.1
         endc
tylg     set   Prgrm+Objct
atrv     set   ReEnt+rev
rev      set   $00
edition  set   1
         mod   eom,name,tylg,atrv,start,size
         org   0
t0       rmb   6
t1       rmb   6
prev     rmb   2
wraps    rmb   1
out      rmb   60
         rmb   200
size     equ   .
name     fcs   /ptmbusy/
         fcb   edition
msg1     fcc   "wraps=10 hw=34.1s F$Time="
         fcb   0
msg2     fcc   " s"
         fcb   0
start    clr   $FD39
         ldd   #$FFFF
         std   $FD3C
         leax  t0,u
         os9   F$Time
         ldd   $FD3C
         std   prev,u
         clr   wraps,u
lp       ldd   $FD3C
         cmpd  prev,u
         bls   lp1
         inc   wraps,u
lp1      std   prev,u
         lda   wraps,u
         cmpa  #10
         blo   lp
         leax  t1,u
         os9   F$Time
* 秒 = (分*60 + 秒) の差（1 時間未満。負なら +3600）
         lda   t1+4,u
         ldb   #60
         mul
         addb  t1+5,u
         adca  #0
         std   prev,u
         lda   t0+4,u
         ldb   #60
         mul
         addb  t0+5,u
         adca  #0
         pshs  d
         ldd   prev,u
         subd  ,s++
         bhs   pr1
         addd  #3600
pr1      pshs  d
         leay  out,u
         leax  msg1,pcr
pc1      lda   ,x+
         beq   pc2
         sta   ,y+
         bra   pc1
pc2      puls  d
         ldx   #10000
         lbsr  dgt
         ldx   #1000
         lbsr  dgt
         ldx   #100
         lbsr  dgt
         ldx   #10
         lbsr  dgt
         tfr   b,a
         adda  #'0'
         sta   ,y+
         leax  msg2,pcr
pc3      lda   ,x+
         beq   pc4
         sta   ,y+
         bra   pc3
pc4      lda   #C$CR
         sta   ,y+
         leax  out,u
         lda   #1
         ldy   #60
         os9   I$WritLn
         clrb
         os9   F$Exit
* D を X で割って商の 1 桁を Y に書く。D = 余り
dgt      pshs  x
         clr   wraps,u
dg1      subd  ,s
         blo   dg2
         inc   wraps,u
         bra   dg1
dg2      addd  ,s++
         pshs  a
         lda   wraps,u
         adda  #'0'
         sta   ,y+
         puls  a
         rts
         emod
eom      equ   *
