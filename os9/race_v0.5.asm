* race_v0.5.asm  版: 0.5（v0.4 から: snap でカウンタを読む直前に一周すると、一周分少なく出た）
* race_v0.4.asm  版: 0.4（v0.3 から）
*   (1) Z80 を待つループで、PTM の一周を数えていなかった
*   (2) 行の複写のループ中に Z80 が終わると、終了時刻を取り損ねた（Z80 の時間が 3.413 s になった）
* race_v0.3.asm  版: 0.3（v0.2 から）
*   (1) Z80 の準備完了を待つ（2 回目の実行で、前回の行数が残っていた）
*   (2) 時間の計算で、下位の借りが抜けていた
* race_v0.2.asm  版: 0.2（v0.1 から: Z80 側 v0.2。Z80 の行数カウンタ RK が ACC と重なっていた不具合の修正）
* SPDX-License-Identifier: MIT
* race_v0.1.asm  版: 0.1  作成: 2026-12-13  FM-11 AD2+ 版 マンデルブロ競演（Matenro の race に倣う）
*   Z80（racez80_v0.3.asm）が画面の上半分、6809 が下半分を、真ん中から外へ向かって計算する。
*   絵は 160 x 100 画素（1 画素 2 x 2 ドット）。描くのはサブシステムのコマンド PUT BLOCK 2。
*   終わると、Z80 と 6809 の時間（PTM タイマ 2）を出す。6809 の時間は絵を描く時間を含む。
         nam   race
         ttl   Mandelbrot race Z80 / 6809
         ifp1
         use   defsfile_v0.1
         endc
tylg     set   Prgrm+Objct
atrv     set   ReEnt+rev
rev      set   $00
edition  set   1
XCTL     equ   $FDB0
XSTAT    equ   $FDB1
XID      equ   $FDB2
XWAH     equ   $FDB3
XWAL     equ   $FDB4
XDAT     equ   $FDB5
XS2M0    equ   $FDBC
NC       equ   160
NR       equ   50
X0       equ   160
Y0       equ   100
         mod   eom,name,tylg,atrv,start,size
         org   0
k        rmb   1
zseen    rmb   1
zsn      rmb   1
c        rmb   1
it       rmb   1
sg       rmb   1
xc       rmb   1
p0       rmb   1
p1       rmb   1
p2       rmb   1
zr       rmb   1
srow     rmb   2
cmdy     rmb   2
src      rmb   2
dst      rmb   2
ca       rmb   2
cb       rmb   2
aa       rmb   2
bb       rmb   2
a2       rmb   2
b2       rmb   2
pp       rmb   2
qq       rmb   2
acc      rmb   2
wr       rmb   2
pa       rmb   2
rem      rmb   2
t4       rmb   4
num      rmb   4
zt       rmb   4
mt       rmb   4
dig      rmb   10
out      rmb   100
rowbuf   rmb   NC
cmd      rmb   80
         rmb   200
size     equ   .
name     fcs   /race/
         fcb   edition
msgnosub fcc   "race: no Z80 sub CPU"
         fcb   C$CR
msgz     fcc   "Z80:  "
         fcb   0
msg68    fcc   "6809: "
         fcb   0
msgs     fcc   " s"
         fcb   0
         use   racez80.inc
start    lda   >XID
         cmpa  #1
         lbne  nosub
         clr   >XCTL
         lda   #1
         sta   >XSTAT              v0.3: 前回の「完了」の呼び出しを消す
         ldx   #0
         lbsr  setwin
         leax  racez80,pcr
         ldy   #racez80n
lz1      lbsr  wbw
         lda   ,x+
         sta   >XDAT
         leay  -1,y
         bne   lz1
         clr   k,u
         clr   zseen,u
         clr   zsn,u
         lda   #1
         sta   >XCTL
rdy1     lda   >XSTAT              v0.3: Z80 の準備完了
         bita  #1
         beq   rdy1
         sta   >XSTAT
         lbsr  rdus0
mainlp   lbsr  row68
         ldb   k,u
         clra
         addd  #50
         std   srow,u
         leax  rowbuf,u
         lbsr  draw
         lbsr  zcatch
         inc   k,u
         lda   k,u
         cmpa  #NR
         blo   mainlp
         leay  mt,u
         lbsr  snap
wz       lbsr  zcatch
         lda   zseen,u
         cmpa  #NR
         blo   wz
         clr   >XCTL
         leay  out,u
         leax  msgz,pcr
         lbsr  puts
         leax  zt,u
         lbsr  tk2ms
         lbsr  fmtms
         leax  msgs,pcr
         lbsr  puts
         lbsr  wrline
         leay  out,u
         leax  msg68,pcr
         lbsr  puts
         leax  mt,u
         lbsr  tk2ms
         lbsr  fmtms
         leax  msgs,pcr
         lbsr  puts
         lbsr  wrline
         clrb
         os9   F$Exit
nosub    leax  msgnosub,pcr
         lda   #2
         ldy   #80
         os9   I$WritLn
         ldb   #1
         os9   F$Exit

zcatch   equ   *
zc1      lbsr  tpoll               v0.4: Z80 待ちの間も PTM の一周を数える
         lbsr  zfin                v0.4: 行の複写の合間も Z80 の終了を見る
         lda   >XS2M0
         cmpa  zseen,u
         bls   zc9
         lda   zseen,u
         sta   zr,u
         ldb   #NC
         mul
         addd  #$4000
         tfr   d,x
         lbsr  setwin
         leax  rowbuf,u
         ldb   #NC
zc2      lbsr  wbw
         lda   >XDAT
         sta   ,x+
         decb
         bne   zc2
         ldb   #49
         subb  zr,u
         clra
         std   srow,u
         leax  rowbuf,u
         lbsr  draw
         inc   zseen,u
         bra   zc1
zc9      rts
zfin     tst   zsn,u
         bne   zf9
         lda   >XS2M0
         cmpa  #NR
         bne   zf9
         leay  zt,u
         lbsr  snap
         inc   zsn,u
zf9      rts

row68    lda   k,u
         ldb   #6
         mul
         addd  #3
         std   cb,u
         ldd   #-560
         std   ca,u
         leax  rowbuf,u
         stx   dst,u
         lda   #NC
         sta   xc,u
pix      lbsr  tpoll
         lbsr  zfin
         ldd   ca,u
         std   aa,u
         tfr   d,x
         lbsr  mulq
         std   a2,u
         ldd   cb,u
         std   bb,u
         tfr   d,x
         lbsr  mulq
         std   b2,u
         clr   it,u
iter     ldd   a2,u
         subd  b2,u
         addd  ca,u
         pshs  d
         ldd   aa,u
         ldx   bb,u
         lbsr  mulq
         lslb
         rola
         addd  cb,u
         std   bb,u
         puls  d
         std   aa,u
         tfr   d,x
         lbsr  mulq
         std   a2,u
         ldd   bb,u
         tfr   d,x
         lbsr  mulq
         std   b2,u
         ldd   a2,u
         addd  b2,u
         cmpd  #1025
         bhs   esc
         inc   it,u
         lda   it,u
         cmpa  #16
         blo   iter
esc      lda   it,u
         cmpa  #16
         bne   col
         clra
         bra   put
col      lsra
         inca
         cmpa  #8
         blo   put
         lda   #7
put      ldx   dst,u
         sta   ,x+
         stx   dst,u
         ldd   ca,u
         addd  #5
         std   ca,u
         dec   xc,u
         lbne  pix
         rts

* D = D*X >> 8, signed Q8 (the values are below 4096 in magnitude)
mulq     std   pp,u
         stx   qq,u
         lda   pp,u
         eora  qq,u
         anda  #$80
         sta   sg,u
         tst   pp,u
         bpl   mq1
         ldd   pp,u
         coma
         comb
         addd  #1
         std   pp,u
mq1      tst   qq,u
         bpl   mq2
         ldd   qq,u
         coma
         comb
         addd  #1
         std   qq,u
mq2      lda   pp+1,u              pl*ql >> 8
         ldb   qq+1,u
         mul
         tfr   a,b
         clra
         std   acc,u
         lda   pp,u                + ph*ql
         ldb   qq+1,u
         mul
         addd  acc,u
         std   acc,u
         lda   pp+1,u              + pl*qh
         ldb   qq,u
         mul
         addd  acc,u
         std   acc,u
         lda   pp,u                + ph*qh << 8
         ldb   qq,u
         mul
         tfr   b,a
         clrb
         addd  acc,u
         tst   sg,u
         beq   mq3
         coma
         comb
         addd  #1
mq3      rts


* X = 160 colours (0-7), srow = 0..99.  4 commands per row.
draw     stx   src,u
         ldd   srow,u
         lslb
         rola
         addd  #Y0
         std   cmdy,u
         clra
         bsr   half
         lda   #1
half     pshs  a
         lbsr  pack80
         lbsr  hdr
         leax  cmd,u
         ldb   #74
         lbsr  send
         ldd   cmdy,u
         addd  #1
         std   cmdy,u
         lbsr  hdr
         leax  cmd,u
         ldb   #74
         lbsr  send
         ldd   cmdy,u
         subd  #1
         std   cmdy,u
         puls  a,pc
pack80   leay  cmd+14,u
         ldx   src,u
         lda   #20
         sta   xc,u
pk1      clr   p0,u
         clr   p1,u
         clr   p2,u
         lda   #4
         pshs  a
pk2      lda   ,x+
         sta   c,u
         lda   c,u
         anda  #1
         ldb   p0,u
         lslb
         lslb
         tsta
         beq   pk0z
         orb   #3
pk0z   stb   p0,u
         lda   c,u
         anda  #2
         ldb   p1,u
         lslb
         lslb
         tsta
         beq   pk1z
         orb   #3
pk1z   stb   p1,u
         lda   c,u
         anda  #4
         ldb   p2,u
         lslb
         lslb
         tsta
         beq   pk2z
         orb   #3
pk2z   stb   p2,u
         dec   ,s
         bne   pk2
         leas  1,s
         lda   p0,u
         sta   ,y
         lda   p1,u
         sta   20,y
         lda   p2,u
         sta   40,y
         leay  1,y
         dec   xc,u
         bne   pk1
         stx   src,u
         rts
hdr      leax  cmd,u
         clr   0,x
         clr   1,x
         lda   #$1E
         sta   2,x
         ldd   #X0
         tst   2,s
         beq   hd1
         addd  #160
hd1      std   3,x
         addd  #159
         std   7,x
         ldd   cmdy,u
         std   5,x
         std   9,x
         clr   11,x
         clr   12,x
         lda   #60
         sta   13,x
         rts
send     pshs  b,x
sd0      lda   $FD05
         bmi   sd0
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

* in: X = the Z80 address.  Waits for the window, sets the address (the read ahead starts)
setwin   lbsr  wbw
         pshs  x
         lda   ,s
         sta   >XWAH
         lda   1,s
         sta   >XWAL
         puls  x,pc

* wait until the window is not busy (XSTAT bit 4); A is kept
wbw      pshs  a,x
         ldx   #0
wb1      lda   >XSTAT
         bita  #$10
         beq   wb9
         leax  -1,x
         bne   wb1
wb9      puls  a,x,pc

*   ---------------------------------------------------------------- the
*   6809: one row, fixed point (Q8) like duoz80.asm
rdus0    clr   $FD39
         ldd   #$FFFF
         std   $FD3C
         lda   $FD39
         ldd   $FD3C
         clra
         clrb
         std   wr,u
         ldd   $FD3C
         std   pa,u
         rts
tpoll    pshs  d
         lda   $FD39
         bita  #2
         beq   tp9
         ldd   $FD3C
         ldd   wr,u
         addd  #1
         std   wr,u
tp9      puls  d,pc
snap     lbsr  tpoll
         ldd   $FD3C
         std   2,y
         lbsr  tpoll               v0.5: 読む間に一周したら、その一周も数える（duo の rdus1 と同じ）
         ldd   wr,u
         std   ,y
         rts
tk2ms    ldd   pa,u
         subd  2,x
         std   num+2,u
         std   t4+2,u
         ldd   ,x
         sbcb  #0                  v0.3: 下位の借り
         sbca  #0
         std   num,u
         std   t4,u
         asl   t4+3,u
         rol   t4+2,u
         rol   t4+1,u
         rol   t4,u
         asl   t4+3,u
         rol   t4+2,u
         rol   t4+1,u
         rol   t4,u
         ldd   num+2,u
         addd  t4+2,u
         std   num+2,u
         ldd   num,u
         adcb  t4+1,u
         adca  t4,u
         std   num,u
         clr   rem,u
         ldb   #32
td2      asl   num+3,u
         rol   num+2,u
         rol   num+1,u
         rol   num,u
         rol   rem,u
         lda   rem,u
         cmpa  #96
         blo   td3
         suba  #96
         sta   rem,u
         inc   num+3,u
td3      decb
         bne   td2
         rts
fmtms    lbsr  u32dec
         leax  dig,u
         ldb   #6
rp1      lda   ,x
         cmpa  #'0'
         bne   rp2
         leax  1,x
         decb
         bne   rp1
rp2      incb
rp3      lda   ,x+
         sta   ,y+
         decb
         bne   rp3
         lda   #'.'
         sta   ,y+
         ldb   #3
rp4      lda   ,x+
         sta   ,y+
         decb
         bne   rp4
         rts

* copy the NUL terminated text at X to Y
puts     lda   ,x+
         beq   pu9
         sta   ,y+
         bra   puts
pu9      rts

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
