* cpm_v0.3.asm  版: 0.3  2026-12-15
*   v0.3: -w（イメージを更新用で開く = CP/M のイメージへ書ける。-i= より前に置く）
*   v0.1 から: -i=B:image で、FM-11 の CP/M の 2D イメージ
*   （327,680 B の OS-9 のファイル）を読み出し専用のドライブにする
*   （cpmimg_v0.1.asm。設計: docs/FM11AD2P_cpm_fd1_image_study_v0.1.md）
* cpm_v0.1.asm  版: 0.1  作成: 2026-12-12  Matenro os9/cpm/cpm.asm（MIT）の Z80 ボード版。8088・68K・グラフィックを除き、窓とドアベルは xlink 経由
* SPDX-License-Identifier: MIT
********************************************************************
* cpm - run a CP/M-80 or CP/M-86 program on the sub CPU of 摩天楼 (Matenro) from OS-9 Level 2
*
*   cpm [-b] [-p=dir] file [arguments]
*
*   -d      debug: log every BDOS call (function, parameter, FCB name) on the error path
*   -b      treat all files as binary (default: files with a text extension such as .C .H .I .ASM .TXT are text)
*   -p=dir  tool directory: a file that is not in the current data directory is also looked for in dir (read only)
*           (the program itself too: `cpm -p=/dd/htc c309 prog.i`)
*
*   sub CPU Z80   file is a CP/M-80 program (.COM), loaded at 0100h of the Z80's 64K
*   sub CPU 8088  file is a CP/M-86 program (.CMD: 128 byte header with group descriptors)
*
* The sub CPU runs the program unchanged.  Every BDOS call (CALL 5 / INT E0h) is handed to this program through
* a request block in the shared RAM and the doorbell of the cross link; this program does the work with OS-9
* system calls (console on the standard paths, files in the current data directory, one OS-9 file per CP/M
* file, 128 byte records) and writes the reply.  The program ends with BDOS function 0 (a warm boot, RET to 0).
* Guest side stubs: z80shim.asm, i8088shim.asm (assembled to shims.inc by mkshims.py).
*
* Implemented BDOS functions (both CPUs): 0 1 2 6 9 10 11 12 13 14 15 16 17 18 19 20 21 22 24 25 26 29 30 32
* 33 34 35 36; CP/M-86 only: 51 52 (DMA base).  Everything else answers 0.  Drive letters are ignored (one drive).
*
* The user state program reaches the cross link in the I/O page ($FFCA-$FFCE of the Level 2 machine) and the
* sub CPU memory through the window port, like `xrun`; run the simulator with -m 1M.  Register interface:
* docs/DESIGN.md.
*
* Credits: the BDOS function numbers, FCB layout and result conventions are those of Digital Research's
* CP/M 2.2 and CP/M-86 (public documentation: the CP/M 2.2 Interface Guide, the CP/M-86 System Guide); the
* .CMD header layout follows the CP/M-86 System Guide.  The module layout (mod/emod, os9 calls) follows the
* sample commands of the NitrOS-9 project (GPL v2), see sim09's misc/shutdown.asm; the definition files are
* NitrOS-9's (read with a09 -I, not copied).  The code is original.
********************************************************************

         nam   cpm
         ttl   Run CP/M-80 and CP/M-86 programs on the sub CPU

         ifp1
         use   defsfile_v0.1
         endc

tylg     set   Prgrm+Objct
atrv     set   ReEnt+rev
rev      set   $00
edition  set   3

         use   cpmdefs_v0.1.asm
GFXV     set   0

         mod   eom,name,tylg,atrv,start,size

         use   cpmdata_v0.3.asm

name     fcs   /cpm/
         fcb   edition

         use   shims_v0.1.inc

msgusage fcc   "usage: cpm [-b -d -k -p=dir -m=B:dir -w -i=B:image] file [arguments]"
         fcb   C$CR
msgnosub fcc   "cpm: no Z80 or 8088 sub CPU"
         fcb   C$CR
msgfile  fcc   "cpm: cannot read the program file"
         fcb   C$CR
msgbad   fcc   "cpm: not a CP/M-86 .CMD file"
         fcb   C$CR
msgc68z  fcc   "cpm: a CP/M-68K .68K program: the sub CPU is the Z80 (subsel 68008)"
         fcb   C$CR
msgcmdz  fcc   "cpm: a CP/M-86 .CMD program: the sub CPU is the Z80 (subsel 8088)"
         fcb   C$CR
msgbig   fcc   "cpm: program too big"
         fcb   C$CR
msgimg   fcc   "cpm: cannot open the image (-i=)"
         fcb   C$CR
msgimsz  fcc   "cpm: the image is not a 2D CP/M disk of 327680 bytes"
         fcb   C$CR
msgwf    fcc   "cpm: a write failed (disk full)"
         fcb   C$CR

* ------------------------------------------------------------------
start    stx   argp,u
         clr   done,u
         clr   wfail,u
         clr   rawf,u
         clr   srchdir,u
         lda   #1                    Z80 ボード専用
         sta   subty,u
         leax  x0name,pcr            ドライバ xlink（窓と割り込み）
         lda   #UPDAT.
         os9   I$Open
         lbcs  nosub
         sta   xpath,u
         ldb   #SS.XInfo
         os9   I$GetStt
         lbcs  nosub
         cmpa  #1
         lbne  nosub
         clra                        hold the sub CPU in reset
         lbsr  zctl
         clra                        the standard paths (kept in variables so that they can be redirected)
         sta   stdi,u
         inca
         sta   stdo,u
         inca
         sta   stde,u
         clr   optb,u
         clr   dbg,u
         clr   keep,u
         clr   tooldir,u
         leax  slots,u               the data area is not cleared by OS-9: free all text slots
         ldy   #clrend-slots
cls1     clr   ,x+
         leay  -1,y
         bne   cls1
         clr   srchdir,u
         ldx   argp,u
opt1     lda   ,x+
         cmpa  #' '
         beq   opt1
         cmpa  #C$CR
         lbeq  usage
         cmpa  #'-'
         lbne  opt9
         lda   ,x+
         anda  #$DF
         cmpa  #'B'
         bne   opt1d
         inc   optb,u
         bra   opt1
opt1d    cmpa  #'D'
         bne   opt1k
         inc   dbg,u
         bra   opt1
opt1k    cmpa  #'K'
         bne   opt1w
         inc   keep,u
         bra   opt1
opt1w    cmpa  #'W'                v0.3: -w: the images that follow are opened for update
         bne   opt2
         inc   imgw,u
         bra   opt1
opt2     cmpa  #'M'
         bne   opt2p
         lda   ,x+                   -m=B:/d1   drive B: is the directory /d1
         lda   ,x+
         lbsr  upcase
         suba  #'A'
         lbmi  usage
         cmpa  #15
         lbhi  usage
         inca
         pshs  a
         leay  drvtab,u
         ldb   #NDRV
om1      tst   ,y
         beq   om2
         leay  DRVSZ,y
         decb
         bne   om1
         leas  1,s
         lbra  usage                 too many
om2      puls  a
         sta   ,y+
         lda   ,x+                   ':'
         ldb   #DRVSZ-2
om3      lda   ,x
         cmpa  #' '
         beq   om4
         cmpa  #C$CR
         beq   om4
         sta   ,y+
         leax  1,x
         decb
         bne   om3
om4      clr   ,y
         lbra  opt1
opt2p    cmpa  #'I'                v0.2: -i=B:/d1/CPM2D00.IMG  drive B: is the CP/M disk image
         lbne  opt2q
         lda   ,x+                   '='
         lda   ,x+
         lbsr  upcase
         suba  #'B'                  B ... P (A is the current directory)
         lbmi  usage
         cmpa  #14
         lbhi  usage
         adda  #2                    the drive + 1
         pshs  a
         leay  drvtab,u
         ldb   #NDRV
oi1      tst   ,y
         beq   oi2
         leay  DRVSZ,y
         decb
         bne   oi1
         leas  1,s
         lbra  usage                 too many
oi2      stb   tmp8,u                NDRV - the index of the entry
         puls  a
         sta   ,y+
         lda   ,x+                   ':'
         stx   tmp16,u               the path
         ldb   #DRVSZ-2
oi3      lda   ,x
         cmpa  #' '
         beq   oi4
         cmpa  #C$CR
         beq   oi4
         sta   ,y+
         leax  1,x
         decb
         bne   oi3
oi4      clr   ,y
         pshs  x
         ldx   tmp16,u
         lda   #READ.
         tst   imgw,u
         beq   oi5
         lda   #UPDAT.
oi5      os9   I$Open
         bcs   oierr
         sta   tmp8b,u
         ldb   #SS.Size
         pshs  u
         os9   I$GetStt
         tfr   u,d
         puls  u
         bcs   oierr
         cmpx  #$0005                327680 = $50000
         bne   oisz
         cmpd  #0
         bne   oisz
         lda   #NDRV
         suba  tmp8,u
         leay  drvimg,u
         ldb   tmp8b,u
         stb   a,y
         puls  x
         lbra  opt1
oierr    leax  msgimg,pcr
         lbra  say
oisz     leax  msgimsz,pcr
         lbra  say
opt2q    cmpa  #'P'
         lbne  usage
         lda   ,x+                   '='
         leay  tooldir,u
opt3     lda   ,x
         cmpa  #' '
         beq   opt4
         cmpa  #C$CR
         beq   opt4
         sta   ,y+
         leax  1,x
         bra   opt3
opt4     clr   ,y
         lbra  opt1
opt9     leax  -1,x
         lbsr  openprog              A = path, X behind the name
         lbcs  nofile
         sta   path,u
         stx   argp,u                X is behind the file name
* a CP/M-68K program (.68K) for the Z80 would hang: say so (subsel 68008)
         lda   -4,x
         cmpa  #'.'
         bne   zchk
         lda   -3,x
         cmpa  #'6'
         bne   zchk
         lda   -2,x
         cmpa  #'8'
         bne   zchk
         lda   -1,x
         anda  #$DF
         cmpa  #'K'
         lbeq  c68z
* a CP/M-86 program (.CMD) for the Z80 would hang: say so (subsel 8088)
zchk     lda   -4,x
         cmpa  #'.'
         bne   zok
         lda   -3,x
         anda  #$DF
         cmpa  #'C'
         bne   zok
         lda   -2,x
         anda  #$DF
         cmpa  #'M'
         bne   zok
         lda   -1,x
         anda  #$DF
         cmpa  #'D'
         lbeq  cmdz
zok
* ---------------------------------------------------------------- Z80: load the .COM file at 0100h
         clr   dseg,u
         clr   dseg+1,u
         leax  z80shim,pcr           the shim at FC00h
         ldy   #z80shimn
         ldd   #$FC00
         lbsr  setlin16
         lbsr  wrsub
         lbsr  loadfile
         lbcs  nofile
         lda   path,u
         os9   I$Close
         ldd   #$0000                zero page: 0000 JP START, 0005 JP BDOS
         lbsr  setlin16
         leax  zp0,pcr
         ldy   #8
         lbsr  wrsub
         clr   doff,u
         lda   #$80
         sta   doff+1,u
         lbsr  tailfcb               command tail and the two FCBs
         ldd   #RQZ80
         lbsr  setrq
         lbsr  clrflag
         lbsr  zack                  a doorbell left by the previous program would look like a request
         lda   #1
         lbsr  zctl                  go
         bra   serve
zp0      fcb   $C3,$C0,$FC,$00,$00,$C3,$06,$FC

* ---------------------------------------------------------------- main loop: serve BDOS calls
serve    lbsr  waitrq
         lbsr  getrq
         tst   dbg,u
         beq   sv1
         lbsr  dbgcall
sv1
         lbsr  dispatch
         tst   dbg,u
         beq   sv2
         lbsr  dbgret
sv2
         lbsr  putrq
         tst   done,u
         beq   serve
         clra                        stop the sub CPU
         lbsr  zctl
         lbsr  cleanup
         tst   srchdir,u
         beq   exit0
         lda   srchdir,u
         os9   I$Close
exit0    tst   wfail,u
         beq   exit1
* the program may not have noticed (the HI-TECH tools do not): the next one would read a cut file
         leax  msgwf,pcr
         lda   #2
         ldy   #80
         os9   I$WritLn
         ldb   #1
         os9   F$Exit
exit1    clrb
         os9   F$Exit


nosub    leax  msgnosub,pcr
         bra   say
SS.XInfo equ   $B0
SS.XCtl  equ   $B2
SS.XPut  equ   $B3
SS.XGet  equ   $B4
SS.XAck  equ   $B5
x0name   fcc   "/x0"
         fcb   C$CR
SS.XWait equ   $B1

usage    leax  msgusage,pcr
         bra   say
nofile   leax  msgfile,pcr
         bra   say
badcmd   leax  msgbad,pcr
         bra   say
cmdz     leax  msgcmdz,pcr
         bra   say
c68z     leax  msgc68z,pcr
         bra   say
toobig   leax  msgbig,pcr
say      lda   #2
         ldy   #80
         os9   I$WritLn
         ldb   #1
         os9   F$Exit

* ------------------------------------------------------------------
* wait for the doorbell of the sub CPU and acknowledge it
waitrq   lda   xpath,u               ドアベルを待つ（ドライバ。割り込みで起こされる）
         ldb   #SS.XWait
         ldx   #100
         os9   I$GetStt
         bcs   waitrq
         cmpa  #1
         bne   waitrq
         lbra  zack

* A = CTL の値を書く（xlink SS.XCtl）
zctl     tfr   a,b
         clra
         tfr   d,y
         ldx   #0
         lda   xpath,u
         ldb   #SS.XCtl
         os9   I$SetStt
         rts

* STAT に書いてドアベルを確認応答する（xlink SS.XAck）
zack     lda   xpath,u
         ldb   #SS.XAck
         os9   I$SetStt
         rts

* request block address -> rqlin (D = low 16 bits, hi byte 0 for the Z80 and 8088)
setrq    clr   rqlin,u
         std   rqlin+1,u
         rts

* read the request: func, parameter, DS
getrq    ldd   rqlin+1,u
         std   lin+1,u
         lda   rqlin,u
         sta   lin,u
         leax  iobuf,u
         ldy   #8
         lbsr  rdsub
         lda   iobuf,u
         sta   func,u
         lda   iobuf+1,u
         sta   parl,u
         lda   iobuf+2,u
         sta   parh,u
         lda   subty,u
         cmpa  #3
         lbeq  gr68
         cmpa  #2
         bne   gr1
         lda   iobuf+5,u             DS high
         sta   rds,u
         lda   iobuf+4,u
         sta   rds+1,u
         rts
gr1      clr   rds,u
         clr   rds+1,u
         rts

* write the reply: AL BL BH AH, then the done flag
putrq    lda   subty,u
         cmpa  #3
         lbeq  putrq68
         ldd   rqlin+1,u
         addd  #8
         std   lin+1,u
         lda   rqlin,u
         sta   lin,u
         lda   r_al,u
         sta   iobuf,u
         lda   r_bl,u
         sta   iobuf+1,u
         lda   r_bh,u
         sta   iobuf+2,u
         lda   r_ah,u
         sta   iobuf+3,u
         lda   #1
         sta   iobuf+4,u
         leax  iobuf,u
         ldy   #5
         lbsr  wrsub
         rts

* clear the "done" flag of the request block before the sub CPU starts
clrflag  ldd   rqlin+1,u
         addd  #12
         std   lin+1,u
         lda   rqlin,u
         sta   lin,u
         clr   iobuf,u
         leax  iobuf,u
         ldy   #1
         lbsr  wrsub
         rts


* ------------------------------------------------------------------
* sub CPU memory access（xlink の窓）。lin+1,lin+2 = Z80 の 16 ビット番地。X = buffer、Y = count。lin は進む
rdsub    cmpy  #0
         beq   rds9
         pshs  y
         ldd   lin+1,u
         pshs  u,d
         lda   xpath,u
         ldb   #SS.XGet
         puls  u                     U = Z80 の番地
         os9   I$GetStt
         puls  u
         puls  d                     D = count
         addd  lin+1,u
         std   lin+1,u
rds9     rts

wrsub    cmpy  #0
         beq   wrs9
         pshs  y
         ldd   lin+1,u
         pshs  u,d
         lda   xpath,u
         ldb   #SS.XPut
         puls  u
         os9   I$SetStt
         puls  u
         puls  d
         addd  lin+1,u
         std   lin+1,u
wrs9     rts

* ------------------------------------------------------------------
* load the rest of the program file into the sub CPU at lin = 000100 (Z80), up to the BDOS at FC00
loadfile ldd   #$0100
         lbsr  setlin16
lf1      lda   path,u
         leax  iobuf,u
         ldy   #256
         os9   I$Read
         bcs   lf8
         pshs  y
         leax  iobuf,u
         lbsr  wrsub
         puls  y
         ldd   lin+1,u
         cmpd  #$FC00
         bhs   lf9
         bra   lf1
lf8      cmpb  #E$EOF
         bne   lfe
         andcc #$FE
         rts
lf9      andcc #$FE
         rts
lfe      orcc  #1
         rts

* ------------------------------------------------------------------
* command tail and the two FCBs of the base page (offset 0 of the segment dseg; 0 for the Z80)
tailfcb  ldx   argp,u
tf1      lda   ,x
         cmpa  #' '
         bne   tf2
         leax  1,x
         bra   tf1
tf2      stx   argp,u
         leay  iobuf+2,u             tail: length, ' ', text (upper case) up to CR
         lda   #' '
         sta   iobuf+1,u
         clrb
tf3      lda   ,x+
         cmpa  #C$CR
         beq   tf4
         cmpb  #120
         bhs   tf3
         tst   keep,u
         bne   tf3a
         lbsr  upcase
tf3a     sta   ,y+
         incb
         bra   tf3
tf4      tstb
         beq   tf5
         incb
tf5      stb   iobuf,u
         bne   tf6
         clr   iobuf+1,u
tf6      ldd   #$0080
         lbsr  basepage
         leax  iobuf,u
         ldb   iobuf,u
         clra
         tfr   d,y
         leay  2,y
         lbsr  wrsub
         ldx   argp,u                FCB 1 and FCB 2
         lbsr  pfcb
         stx   argp,u
         ldd   #$005C
         lbsr  basepage
         leax  fcb,u
         ldy   #36
         lbsr  wrsub
         ldx   argp,u
         lbsr  pfcb
         ldd   #$006C
         lbsr  basepage
         leax  fcb,u
         ldy   #16                   FCB 2 is 16 bytes: the rest of it would overwrite the command tail
         lbsr  wrsub
         rts

* lin = dseg * 16 + D
basepage std   ptrp,u
         ldd   dseg,u
         std   ptrs,u
         lbra  calcptr


* parse a file name argument at ,X into fcb ; X advances behind the token
pfcb     leay  fcb,u
         ldb   #36
pf0      clr   ,y+
         decb
         bne   pf0
         leay  fcb+1,u
         ldb   #11
         lda   #' '
pf1      sta   ,y+
         decb
         bne   pf1
pf2      lda   ,x
         cmpa  #' '
         bne   pf3
         leax  1,x
         bra   pf2
pf3      lda   1,x                   drive letter?
         cmpa  #':'
         bne   pf4
         lda   ,x
         lbsr  upcase
         suba  #'A'-1
         sta   fcb,u
         leax  2,x
pf4      leay  fcb+1,u
         ldb   #8
pf5      lda   ,x
         cmpa  #C$CR
         beq   pf9
         cmpa  #' '
         beq   pf9
         cmpa  #'.'
         beq   pf6
         leax  1,x
         cmpa  #'*'
         beq   pfstar
         lbsr  upcase
         tstb
         beq   pf5
         sta   ,y+
         decb
         bra   pf5
pfstar   lda   #'?'
pfs1     tstb
         beq   pf5
         sta   ,y+
         decb
         bra   pfs1
pf6      leax  1,x                   skip '.', extension
         leay  fcb+9,u
         ldb   #3
pf7      lda   ,x
         cmpa  #C$CR
         beq   pf9
         cmpa  #' '
         beq   pf9
         leax  1,x
         cmpa  #'*'
         beq   pfstar2
         lbsr  upcase
         tstb
         beq   pf7
         sta   ,y+
         decb
         bra   pf7
pfstar2  lda   #'?'
pfs2     tstb
         beq   pf7
         sta   ,y+
         decb
         bra   pfs2
pf9      rts

gr68     rts
putrq68  rts
load68   rts
         use   cpmengine_v0.3.asm

         emod
eom      equ   *
         end
