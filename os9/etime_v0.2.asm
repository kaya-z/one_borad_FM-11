* SPDX-License-Identifier: MIT
********************************************************************
* etime_v0.2.asm  版: 0.2（v0.1 から: PTM のタイマ 2 を使い、ミリ秒まで測る） / 旧 0.1  作成: 2026-12-13（v0.1 は 2026-12-12）
* etime - コマンドを動かして、かかった時間を出す（FM-11 AD2+ ワンボード、OS-9 Level 2）
*
*   etime command [arguments]
*
*   Elapsed 0:01:23.456 (83.456 s)
*
* 時間は PTM（MC6840、$FD38-）のタイマ 2（外部クロック 19.2 kHz、16 ビット、連続、割り込み無し）で測る。分解能 52 µs。
* タイマ 2 は 65536 tick（約 3.41 秒）で 1 周するので、周回数は F$Time の秒（誤差 ±1 秒）から決める:
*   経過 tick = k*65536 + (開始値 - 終了値)、k = round((秒*19200 - 差) / 65536)。24 時間未満の時間を測れる（日付をまたいでもよい）。
* OS-9 の時計はタイマ 3 を使う（Clock モジュールで確認）ので、タイマ 3 とブザー（タイマ 1）には触れない。CR2 の bit0 は 0 のまま。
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
edition  set   2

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
dv       rmb   2
pa       rmb   2                 PTM の開始値
pb       rmb   2                 終了値
dp       rmb   2                 差
tot      rmb   4
w        rmb   4
sv       rmb   4                 経過の整数秒
fr       rmb   2                 余り tick（0〜19199）
ms       rmb   2
cn       rmb   1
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
         lbsr  skipsp                引数の前の空白を飛ばす（シェルと同じ。` 100` のままだと sleep が数を読めず、永久に眠る）
         stx   pp,u
         leay  ,x
cm3      lda   ,y+
         cmpa  #C$CR
         bne   cm3
         tfr   y,d
         subd  pp,u                  the length of the parameters with the CR
         std   plen,u
         clr   $FD39                 CR2 = 0: タイマ 2 = 外部クロック、16 ビット、連続、割り込み無し、出力無し
         ldd   #$FFFF
         std   $FD3C                 ラッチ = $FFFF（カウンタへ読み込まれる）
         leax  t0,u
         os9   F$Time
         ldd   $FD3C
         std   pa,u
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
         ldd   $FD3C
         std   pb,u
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
         lbsr  addn
         lda   dm,u
         ldx   #60
         lbsr  addn
         ldb   ds,u
         clra
         tfr   d,x
         lda   #1
         lbsr  addn
* ---- PTM: 経過 tick = k*65536 + 差。num = 秒（F$Time）から k を決める
         ldd   pa,u
         subd  pb,u
         std   dp,u                  差 = 開始値 - 終了値（mod 65536）
         ldd   num,u
         std   w,u
         ldd   num+2,u
         std   w+2,u
         std   tot+2,u
         ldd   w,u
         std   tot,u                 tot = S
         lbsr  shw
         lbsr  addw                  tot = S*3
         lbsr  shw
         lbsr  shw
         lbsr  addw                  tot = S*3 + S*8 = S*11
         lbsr  shw
         lbsr  shw
         lbsr  shw
         lbsr  addw                  tot = S*11 + S*64 = S*75
         lda   tot+1,u               tot = S*75（結果）を 8 ビット左へ: S*19200
         sta   tot,u
         lda   tot+2,u
         sta   tot+1,u
         lda   tot+3,u
         sta   tot+2,u
         clr   tot+3,u
         ldd   tot+2,u               y = S*19200 - 差（負なら 0）
         subd  dp,u
         std   tot+2,u
         bcc   rk2
         ldd   tot,u
         subd  #1
         std   tot,u
         bcc   rk2
         clr   tot,u
         clr   tot+1,u
         clr   tot+2,u
         clr   tot+3,u
rk2      ldd   tot+2,u               四捨五入: y + $8000
         addd  #$8000
         std   tot+2,u
         bcc   rk3
         ldd   tot,u
         addd  #1
         std   tot,u
rk3      ldd   dp,u                  経過 tick = k:差（上位ワード = k）
         std   tot+2,u
* 経過 tick / 19200 = 秒、余り = tick
         ldd   tot,u
         std   num,u
         ldd   tot+2,u
         std   num+2,u
         ldx   #19200
         lbsr  div16
         ldd   rem,u
         std   fr,u
         ldd   num,u
         std   sv,u
         ldd   num+2,u
         std   sv+2,u
* 時 分 秒
         ldx   #3600
         lbsr  div16
         ldb   num+3,u
         stb   dh,u
         clr   num,u
         clr   num+1,u
         ldd   rem,u
         std   num+2,u
         ldx   #60
         lbsr  div16
         ldb   num+3,u
         stb   dm,u
         ldb   rem+1,u
         stb   ds,u
* ミリ秒 = 余り tick * 5 / 96
         clr   num,u
         clr   num+1,u
         clr   num+2,u
         clr   num+3,u
         lda   #5
         sta   cn,u
ms1      ldd   num+2,u
         addd  fr,u
         std   num+2,u
         bcc   ms2
         inc   num+1,u
ms2      dec   cn,u
         bne   ms1
         ldx   #96
         lbsr  div16
         ldd   num+2,u
         std   ms,u
* 書く: Elapsed H:MM:SS.mmm (N.mmm s)
         leay  out,u
         leax  msgel,pcr
         lbsr  puts
         lda   dh,u
         lbsr  put2
         lda   #':'
         sta   ,y+
         lda   dm,u
         lbsr  put2d
         lda   #':'
         sta   ,y+
         lda   ds,u
         lbsr  put2d
         lda   #'.'
         sta   ,y+
         lbsr  put3
         leax  msgop,pcr
         lbsr  puts
         ldd   sv,u
         std   num,u
         ldd   sv+2,u
         std   num+2,u
         lbsr  u32dec
         lbsr  putdec
         lda   #'.'
         sta   ,y+
         lbsr  put3
         leax  msgs,pcr
         lbsr  puts
         lbsr  wrline
         rts

* w = w * 2
shw      asl   w+3,u
         rol   w+2,u
         rol   w+1,u
         rol   w,u
         rts
* tot = tot + w
addw     ldd   tot+2,u
         addd  w+2,u
         std   tot+2,u
         ldd   tot,u
         adcb  w+1,u
         adca  w,u
         std   tot,u
         rts

* num（32 ビット）/ X（16 ビット）→ num = 商、rem = 余り
div16    stx   dv,u
         clr   rem,u
         clr   rem+1,u
         lda   #32
         sta   cn,u
dv1      asl   num+3,u
         rol   num+2,u
         rol   num+1,u
         rol   num,u
         rol   rem+1,u
         rol   rem,u
         ldd   rem,u
         subd  dv,u
         blo   dv2
         std   rem,u
         inc   num+3,u
dv2      dec   cn,u
         bne   dv1
         rts

* ms（0〜999）を 3 桁で Y に書く
put3     ldd   ms,u
         clr   cn,u
p3a      subd  #100
         blo   p3b
         inc   cn,u
         bra   p3a
p3b      addd  #100
         pshs  d
         lda   cn,u
         adda  #'0'
         sta   ,y+
         puls  d
         clr   cn,u
p3c      subd  #10
         blo   p3d
         inc   cn,u
         bra   p3c
p3d      addd  #10
         pshs  b
         lda   cn,u
         adda  #'0'
         sta   ,y+
         puls  a
         adda  #'0'
         sta   ,y+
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
