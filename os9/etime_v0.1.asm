* SPDX-License-Identifier: MIT
********************************************************************
* etime_v0.1.asm  版: 0.1  作成: 2026-12-12
* etime - コマンドを動かして、かかった時間を出す（FM-11 AD2+ ワンボード、OS-9 Level 2）
*
*   etime command [arguments]
*
*   Elapsed 0:01:23 (83 s)
*
* 時間は OS-9 の時計（F$Time）から読む。分解能は 1 秒。24 時間未満の時間を測れる（日付をまたいでもよい）。
* Matenro の os9/etime/etime.asm（MIT）から作った: XLINK のマイクロ秒カウンタと -c を外し、F$Time にした。
* シェルの組み込みコマンド（chd など）は測れない: `etime shell <手順ファイル` のように使う。終了ステータスはコマンドのもの。
********************************************************************

         nam   etime
         ttl   Time a command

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
t0       rmb   6                 F$Time の結果（年 月 日 時 分 秒）
t1       rmb   6
nm       rmb   2                 the command name
pp       rmb   2                 the parameters behind the name
plen     rmb   2
status   rmb   1
dh       rmb   1                 経過時間（時 分 秒）
dm       rmb   1
ds       rmb   1
num      rmb   4
rem      rmb   2
dig      rmb   10
out      rmb   100
         rmb   200               stack
size     equ   .

name     fcs   /etime/
         fcb   edition

msgusage fcc   "usage: etime command [arguments]"
         fcb   C$CR
msgel    fcc   "Elapsed "
         fcb   0
msgop    fcc   " ("
         fcb   0
msgs     fcc   " s)"
         fcb   0

start    lbsr  skipsp
         cmpa  #C$CR
         lbeq  usage
         stx   nm,u                  the name of the command
cm1      lda   ,x+
         cmpa  #' '
         beq   cm2
         cmpa  #C$CR
         bne   cm1
cm2      leax  -1,x                  X = the character behind the name (a blank or the CR)
         stx   pp,u
         leay  ,x
cm3      lda   ,y+
         cmpa  #C$CR
         bne   cm3
         tfr   y,d
         subd  pp,u                  the length of the parameters with the CR
         std   plen,u
         leax  t0,u
         os9   F$Time
* run the command and wait
         ldx   nm,u
         ldy   plen,u
         pshs  u
         ldu   pp,u
         lda   #Prgrm+Objct
         clrb
         os9   F$Fork
         puls  u
         bcs   ferr
         os9   F$Wait
         stb   status,u
         leax  t1,u
         os9   F$Time
         lbsr  report
         bra   fin
ferr     stb   status,u              (the shell shows the error: it is the exit status)
fin      ldb   status,u
         os9   F$Exit

usage    leax  msgusage,pcr
         lda   #2
         ldy   #80
         os9   I$WritLn
         ldb   #1
         os9   F$Exit

* skip blanks at X; A = the first other character
skipsp   lda   ,x+
         cmpa  #' '
         beq   skipsp
         leax  -1,x
         rts


* ---------------------------------------------------------------- the report
* 経過 = t1 - t0（時 分 秒だけ。借りを繰り上げ、負なら 24 時間を足す）
report   lda   t1+5,u
         suba  t0+5,u
         bhs   rs1
         adda  #60
         ldb   t1+4,u
         decb
         stb   t1+4,u
rs1      sta   ds,u
         lda   t1+4,u
         suba  t0+4,u
         bhs   rs2
         adda  #60
         ldb   t1+3,u
         decb
         stb   t1+3,u
rs2      sta   dm,u
         lda   t1+3,u
         suba  t0+3,u
         bhs   rs3
         adda  #24
rs3      sta   dh,u
* 秒数 num = dh*3600 + dm*60 + ds
         clr   num,u
         clr   num+1,u
         clr   num+2,u
         clr   num+3,u
         lda   dh,u
         ldx   #3600
         bsr   addn
         lda   dm,u
         ldx   #60
         bsr   addn
         ldb   ds,u
         clra
         tfr   d,x
         lda   #1
         bsr   addn
* 書く: Elapsed H:MM:SS (N s)
         leay  out,u
         leax  msgel,pcr
         lbsr  puts
         lda   dh,u
         lbsr  put2
         lda   #':'
         sta   ,y+
         lda   dm,u
         bsr   put2d
         lda   #':'
         sta   ,y+
         lda   ds,u
         bsr   put2d
         leax  msgop,pcr
         lbsr  puts
         lbsr  u32dec
         lbsr  putdec
         leax  msgs,pcr
         lbsr  puts
         lbsr  wrline
         rts

* num += A * X（A 回、X を足す）
addn     tsta
         beq   an9
an1      pshs  a
         tfr   x,d
         addd  num+2,u
         std   num+2,u
         bcc   an2
         ldd   num,u
         addd  #1
         std   num,u
an2      puls  a
         deca
         bne   an1
an9      rts

* A（0〜99）を 2 桁で Y に書く（先頭の 0 を含む）
put2d    clrb
p2a      cmpa  #10
         blo   p2b
         suba  #10
         incb
         bra   p2a
p2b      pshs  a
         tfr   b,a
         adda  #'0'
         sta   ,y+
         puls  a
         adda  #'0'
         sta   ,y+
         rts
* A（0〜23）を、先頭の 0 なしで Y に書く
put2     cmpa  #10
         bhs   put2d
         adda  #'0'
         sta   ,y+
         rts

* copy the NUL terminated text at X to Y
puts     lda   ,x+
         beq   pu9
         sta   ,y+
         bra   puts
pu9      rts

* write the digits of dig to Y without the leading zeros (the last digit stays)
putdec   leax  dig,u
         ldb   #9
pd1      lda   ,x
         cmpa  #'0'
         bne   pd2
         leax  1,x
         decb
         bne   pd1
pd2      incb
pd3      lda   ,x+
         sta   ,y+
         decb
         bne   pd3
         rts

* end the line at Y with a CR and write it
wrline   lda   #C$CR
         sta   ,y+
         leax  out,u
         pshs  x
         tfr   y,d
         subd  ,s++
         tfr   d,y
         lda   #1
         os9   I$WritLn
         rts


* the 32 bit number num -> 10 decimal digits in dig (ASCII with leading zeros); num is used up
u32dec   leax  dig+10,u
         ldb   #10
ud1      pshs  b,x
         clr   rem,u
         ldb   #32
ud2      asl   num+3,u
         rol   num+2,u
         rol   num+1,u
         rol   num,u
         rol   rem,u
         lda   rem,u
         cmpa  #10
         blo   ud3
         suba  #10
         sta   rem,u
         inc   num+3,u
ud3      decb
         bne   ud2
         puls  b,x
         lda   rem,u
         adda  #'0'
         sta   ,-x
         decb
         bne   ud1
         rts

         emod
eom      equ   *
         end
