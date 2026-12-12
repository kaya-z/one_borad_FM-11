* SPDX-License-Identifier: MIT
* xrun_v0.1.asm  版: 0.1  作成: 2026-12-12
********************************************************************
* xrun - Z80 ボードのメモリへプログラムを読み込んで走らせる（窓版。ドライバ xlink 経由）
*
*   xrun [-l=hex] file [n]
*
*   file  Z80 のプログラムの生のバイナリ（.com など）
*   -l=   読み込む番地（16 進）。既定 0。0 以外のときは、番地 0 に JP を置く（Z80 は 0 から始まるため）
*   n     （10 進 0-255）起動後、Z80 の「ready」ドアベルを待ち、n を M2S0 に入れてドアベル（INT）を鳴らし、
*         返事を待って、S2M0-3 を 16 進で表示する（Z80 側は os9/sumz80_v0.1.asm の約束）
*
* 元: Matenro os9/xrun.asm（MIT）。レジスタ直アクセスをやめ、ドライバ xlink（/x0）の GetStat/SetStat にした。
* 設計: docs/FM11AD2P_z80bd_sw6809_design_v0.2.md
********************************************************************

         nam   xrun
         ttl   Load and run the Z80 board program

         ifp1
         use   defsfile_v0.1
         endc

tylg     set   Prgrm+Objct
atrv     set   ReEnt+rev
rev      set   $00
edition  set   1

SS.XInfo equ   $B0
SS.XWait equ   $B1
SS.XCtl  equ   $B2
SS.XPut  equ   $B3
SS.XGet  equ   $B4
SS.XAck  equ   $B5
SS.XMbox equ   $B6
SS.XRing equ   $B7

         mod   eom,name,tylg,atrv,start,size

         org   0
path     rmb   1                 プログラムのファイル
xp       rmb   1                 /x0
haven    rmb   1
nval     rmb   1
entry    rmb   2
loadad   rmb   2
cnt      rmb   2
tmp      rmb   1
fname    rmb   2
out      rmb   40
buf      rmb   256
         rmb   200
size     equ   .

name     fcs   /xrun/
         fcb   edition

devname  fcc   "/x0"
         fcb   C$CR
msgnosub fcc   "xrun: no Z80 board (cannot open /x0)"
         fcb   C$CR
msgerr   fcc   "xrun: cannot read the file"
         fcb   C$CR
msgxfer  fcc   "xrun: cannot write the Z80 memory"
         fcb   C$CR
msgtmo   fcc   "xrun: the Z80 did not answer"
         fcb   C$CR
msgrun   fcc   "Z80 started"
         fcb   C$CR

* ------------------------------------------------------------------
start    clr   haven,u
         clr   nval,u
         clr   entry,u
         clr   entry+1,u
skip     lda   ,x+
         cmpa  #' '
         beq   skip
         cmpa  #'-'
         bne   getname
         lda   ,x+                 'l'
         lda   ,x+                 '='
         clr   entry,u
         clr   entry+1,u
hexloop  lda   ,x+
         lbsr  hexval
         bcs   hexend
         stb   tmp,u
         ldd   entry,u
         lslb
         rola
         lslb
         rola
         lslb
         rola
         lslb
         rola
         orb   tmp,u
         std   entry,u
         bra   hexloop
hexend   lda   ,x+
         cmpa  #' '
         beq   hexend
getname  leax  -1,x
         stx   fname,u
* --- /x0 を開き、ID を確かめる
         leax  devname,pcr
         lda   #UPDAT.
         os9   I$Open
         lbcs  nosub
         sta   xp,u
         ldb   #SS.XInfo
         os9   I$GetStt
         lbcs  nosub
         cmpa  #1
         lbne  nosub
* --- プログラムのファイルを開く
         ldx   fname,u
         lda   #READ.
         os9   I$Open
         lbcs  rderr
         sta   path,u
* --- 引数の 10 進数 n
         ldx   fname,u
nskip    lda   ,x+                 ファイル名を飛ばす
         cmpa  #' '
         beq   nsp
         cmpa  #C$CR
         bne   nskip
         bra   numdone
nsp      lda   ,x+
         cmpa  #' '
         beq   nsp
         suba  #'0'
         cmpa  #9
         bhi   numdone
         lda   -1,x
numloop  suba  #'0'
         cmpa  #9
         bhi   numend
         sta   tmp,u
         lda   nval,u
         ldb   #10
         mul
         addb  tmp,u
         stb   nval,u
         lda   ,x+
         bra   numloop
numend   lda   #1
         sta   haven,u
numdone  equ   *
* --- Z80 をリセットに保ち、ファイルを窓で書く
         clra
         lbsr  xctl
         ldd   entry,u
         std   loadad,u
rdloop   lda   path,u
         leax  buf,u
         ldy   #256
         os9   I$Read
         bcs   rdend
         sty   cnt,u
         leax  buf,u
         ldy   cnt,u
         lbsr  xput
         lbcs  xerr
         ldd   loadad,u
         addd  cnt,u
         std   loadad,u
         bra   rdloop
rdend    cmpb  #E$EOF
         lbne  rderr
         lda   path,u
         os9   I$Close
* --- 番地 0 に JP entry
         ldd   entry,u
         beq   go
         lda   #$C3
         sta   buf,u
         lda   entry+1,u
         sta   buf+1,u
         lda   entry,u
         sta   buf+2,u
         clr   loadad,u
         clr   loadad+1,u
         leax  buf,u
         ldy   #3
         lbsr  xput
         lbcs  xerr
go       lbsr  xack                前のドアベルを消す
         lda   #1                  RUN
         lbsr  xctl
         tst   haven,u
         bne   talk
         leax  msgrun,pcr
         lbra  say
talk     lbsr  waitrx
         lbcs  timeout
         clra
         clrb
         tfr   d,x                 M2S0
         lda   nval,u
         tfr   a,b
         clra
         tfr   d,y
         lda   xp,u
         ldb   #SS.XMbox
         os9   I$SetStt
         clra                      DOOR: bit7 = 0 で Z80 の INT
         clrb
         tfr   d,y
         lda   xp,u
         ldb   #SS.XRing
         os9   I$SetStt
         lbsr  waitrx
         lbcs  timeout
         leax  out,u
         lda   #'r'
         sta   ,x+
         lda   #'e'
         sta   ,x+
         lda   #'p'
         sta   ,x+
         lda   #'l'
         sta   ,x+
         lda   #'y'
         sta   ,x+
         lda   #':'
         sta   ,x+
         clr   tmp,u               番号 0-3
hexout   lda   #' '
         sta   ,x+
         pshs  x
         ldb   tmp,u
         clra
         tfr   d,x
         lda   xp,u
         ldb   #SS.XMbox
         os9   I$GetStt            A = S2M[tmp]
         puls  x
         lbsr  puthex
         inc   tmp,u
         lda   tmp,u
         cmpa  #4
         bne   hexout
         lda   #C$CR
         sta   ,x
         leax  out,u
         bra   say
xerr     leax  msgxfer,pcr
         bra   say
timeout  leax  msgtmo,pcr
         bra   say
nosub    leax  msgnosub,pcr
         bra   say
rderr    leax  msgerr,pcr
say      lda   #1
         ldy   #60
         os9   I$WritLn
         clrb
         os9   F$Exit

* ------------------------------------------------------------------
* Z80 のドアベル（S2M）を待って確認応答する。時間切れは C = 1
waitrx   ldb   #5                  100 tick を 5 回
wr1      pshs  b
         ldx   #100
         lda   xp,u
         ldb   #SS.XWait
         os9   I$GetStt
         puls  b
         bcs   wr9
         cmpa  #1
         beq   wr2
         decb
         bne   wr1
wr9      orcc  #1
         rts
wr2      lbsr  xack
         andcc #$FE
         rts

* A = CTL の値を書く
xctl     tfr   a,b
         clra
         tfr   d,y
         ldx   #0
         lda   xp,u
         ldb   #SS.XCtl
         os9   I$SetStt
         rts

* STAT に書いてドアベルを確認応答する
xack     lda   xp,u
         ldb   #SS.XAck
         os9   I$SetStt
         rts

* X = バッファ、Y = 長さ、loadad,u = Z80 の番地。出口: C = 1 は失敗
xput     ldd   loadad,u
         pshs  u
         pshs  d
         lda   xp,u
         ldb   #SS.XPut
         puls  u                   U = Z80 の番地（R$U）
         os9   I$SetStt
         puls  u
         rts

* ASCII hex digit in A -> value in B, C clear; C set when not a hex digit
hexval   cmpa  #'0'
         blo   nothex
         cmpa  #'9'
         bhi   hexalpha
         suba  #'0'
         bra   hexok
hexalpha anda  #$DF
         cmpa  #'A'
         blo   nothex
         cmpa  #'F'
         bhi   nothex
         suba  #'A'-10
hexok    tfr   a,b
         andcc #$FE
         rts
nothex   orcc  #1
         rts

* A -> two hex digits at ,X+
puthex   pshs  a
         lsra
         lsra
         lsra
         lsra
         bsr   nib
         puls  a
         anda  #$0F
nib      adda  #'0'
         cmpa  #'9'
         bls   nib2
         adda  #7
nib2     sta   ,x+
         rts

         emod
eom      equ   *
         end
