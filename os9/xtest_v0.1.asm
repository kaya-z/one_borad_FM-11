* SPDX-License-Identifier: MIT
* xtest_v0.1.asm  版: 0.1  作成: 2026-12-12
* xtest - xlink ドライバ（窓版）の試験コマンド。OS-9 L2 の上で動かし、結果を 1 行ずつ表示する。
*   1. /x0 を開く、SS.XInfo の ID = 1
*   2. XPut で Z80 のプログラム（25 バイト）を $0000 へ書き、XGet で読み戻して比べる
*   3. M2S0 = $41、XCtl で RUN + IEN、XWait でドアベルを待ち、S2M0 = $42 を読む
* Z80 のプログラム（hello の試験と同じ）: LD SP,0 / OUT (0E),'O' / OUT (0E),'K' / IN A,(04) / INC A /
*   LD (8000H),A / LD A,(8000H) / OUT (08),A / OUT (01),A / HALT
         nam   xtest
         ttl   xlink test

         ifp1
         use   defsfile_v0.1
         endc

SS.XInfo equ   $B0
SS.XWait equ   $B1
SS.XCtl  equ   $B2
SS.XPut  equ   $B3
SS.XGet  equ   $B4
SS.XAck  equ   $B5
SS.XMbox equ   $B6
PLEN     equ   25

         mod   eom,name,Prgrm+Objct,Reent+1,start,size

         org   0
path     rmb   1
rbuf     rmb   32
ecode    rmb   1
out      rmb   12
         rmb   200
size     equ   .

name     fcs   /xtest/
         fcb   1

devname  fcc   "/x0"
         fcb   C$CR
prog     fcb   49,0,0,62,79,211,14,62,75,211,14,219,4,60,50,0,128,58,0,128,211,8,211,1,118
m_open   fcc   "xtest: cannot open /x0"
         fcb   C$CR
m_id     fcc   "xtest: ID is not 1 (no Z80 board)"
         fcb   C$CR
m_idok   fcc   "xtest: ID = 1  OK"
         fcb   C$CR
m_put    fcc   "xtest: XPut error"
         fcb   C$CR
m_get    fcc   "xtest: XGet error"
         fcb   C$CR
m_cmpng  fcc   "xtest: window read-back NG"
         fcb   C$CR
m_cmpok  fcc   "xtest: window write/read  OK"
         fcb   C$CR
m_tmo    fcc   "xtest: Z80 did not ring (timeout)"
         fcb   C$CR
m_runng  fcc   "xtest: Z80 result NG"
         fcb   C$CR
m_runok  fcc   "xtest: Z80 ran, S2M0 = $42  OK"
         fcb   C$CR

start    leax  devname,pcr
         lda   #UPDAT.
         os9   I$Open
         stb   ecode,u
         lbcs  e_open
         sta   path,u
* 1. ID
         lda   path,u
         ldb   #SS.XInfo
         os9   I$GetStt
         stb   ecode,u
         lbcs  e_id
         cmpa  #1
         lbne  e_id
         leax  m_idok,pcr
         lbsr  say
* 2. window
         leax  prog,pcr
         ldy   #PLEN
         lda   path,u
         ldb   #SS.XPut
         pshs  u
         ldu   #0                Z80 の番地 $0000（R$U）
         os9   I$SetStt
         stb   ecode,u
         puls  u
         lbcs  e_put
         leax  rbuf,u
         ldy   #PLEN
         lda   path,u
         ldb   #SS.XGet
         pshs  u
         ldu   #0
         os9   I$GetStt
         stb   ecode,u
         puls  u
         lbcs  e_get
         leax  prog,pcr
         leay  rbuf,u
         ldb   #PLEN
cmp1     lda   ,x+
         cmpa  ,y+
         lbne  e_cmp
         decb
         bne   cmp1
         leax  m_cmpok,pcr
         lbsr  say
* 3. run
         ldx   #0                M2S0
         ldy   #$41
         lda   path,u
         ldb   #SS.XMbox
         os9   I$SetStt
         stb   ecode,u
         lbcs  e_put
         ldx   #0
         ldy   #$11              RUN + IEN
         lda   path,u
         ldb   #SS.XCtl
         os9   I$SetStt
         stb   ecode,u
         lbcs  e_put
         ldx   #100
         lda   path,u
         ldb   #SS.XWait
         os9   I$GetStt
         stb   ecode,u
         lbcs  e_tmo
         cmpa  #1
         lbne  e_tmo
         ldx   #0
         lda   path,u
         ldb   #SS.XMbox
         os9   I$GetStt
         stb   ecode,u
         lbcs  e_get
         cmpa  #$42
         lbne  e_run
         leax  m_runok,pcr
         lbsr  say
         clrb
         os9   F$Exit

say      lda   #1
         ldy   #80
         os9   I$WritLn
         stb   ecode,u
         rts
e_open   leax  m_open,pcr
         bra   fail
e_id     leax  m_id,pcr
         bra   fail
e_put    leax  m_put,pcr
         bra   fail
e_get    leax  m_get,pcr
         bra   fail
e_cmp    clr   ecode,u
         leax  m_cmpng,pcr
         bra   fail
e_tmo    leax  m_tmo,pcr
         bra   fail
e_run    clr   ecode,u
         leax  m_runng,pcr
fail     lbsr  say
         ldb   ecode,u
         beq   fx9
         leax  out,u
         lda   #'#'
         sta   ,x+
         lda   #'0'
h1       cmpb  #100
         blo   h2
         subb  #100
         inca
         bra   h1
h2       sta   ,x+
         lda   #'0'
h3       cmpb  #10
         blo   h4
         subb  #10
         inca
         bra   h3
h4       sta   ,x+
         tfr   b,a
         adda  #'0'
         sta   ,x+
         lda   #C$CR
         sta   ,x
         leax  out,u
         lbsr  say
fx9      ldb   #1
         os9   F$Exit

         emod
eom      equ   *
         end
