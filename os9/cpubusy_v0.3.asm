********************************************************************
* cpubusy_v0.3.asm  版: 0.3（v0.2 から: ループの前に ANDCC #$AF で I・F を下ろす）  作成: 2026-12-13版: 0.2（v0.1 から: CC・$FD03・PTM 状態も表示。ループを 30 x 65536 回に短縮） / 旧 0.1（ptmbusy v0.2 から: PTM に触れず、計算だけで忙しくする）  作成: 2026-12-13
* cpubusy - CPU が忙しいとき、OS-9 の時計が遅れるかの試験
*   LEAX/BNE の空ループを 130 x 65536 回（2MHz で約 34 秒）回し、その間の F$Time の進みを秒で表示する
*   F$Time が 34 前後なら、計算だけで忙しくても時計は遅れない（実時間は手元の時計で測る）
*   表示: 130 x 65536 loops: F$Time=NN s
********************************************************************
         nam   cpubusy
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
cc0      rmb   1
f03      rmb   1
f39      rmb   1
out      rmb   60
         rmb   200
size     equ   .
name     fcs   /cpubusy/
         fcb   edition
msg1     fcc   "F$Time(s) cc fd03 fd39 = "
         fcb   0
msg2     fcc   " "
         fcb   0
start    tfr   cc,a
         sta   cc0,u
         andcc #$AF                  I と F を下ろす（IRQ・FIRQ を許可）
         leax  t0,u
         os9   F$Time
         lda   #30
         sta   wraps,u
lo       ldx   #0
li       leax  -1,x
         bne   li
         dec   wraps,u
         bne   lo
         lda   $FD03
         sta   f03,u
         lda   $FD39
         sta   f39,u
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
         lda   #' '
         sta   ,y+
         lda   cc0,u
         lbsr  hex2
         lda   #' '
         sta   ,y+
         lda   f03,u
         lbsr  hex2
         lda   #' '
         sta   ,y+
         lda   f39,u
         lbsr  hex2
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
