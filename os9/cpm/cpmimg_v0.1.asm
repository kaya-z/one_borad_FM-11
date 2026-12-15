* cpmimg_v0.1.asm  版: 0.1  作成: 2026-12-15  ライセンス: MIT
* cpm のイメージのドライブ（cpm -i=B:/d1/CPM2D00.IMG）。
* FM-11 の CP/M の 2D ディスク・イメージ（327,680 B）を、
* OS-9 のふつうのファイルとして開き、CP/M のファイル・システムを読む。
* 段階 1: 読み出しだけ（書く機能は R/O のエラー）。
* 設計: docs/FM11AD2P_cpm_fd1_image_study_v0.1.md
* 参照モデル: tools/cpmimg_v0.1.py（レコードの引き方が同じ）
*
* the format (FM CP/M-80 2D): reserved 16384 bytes, blocks of 2K, DSM 151, DRM 127 (directory = blocks 0 and 1, 4K),
* 8 bit block numbers (16 per entry), EXM 1 (one entry = two logical extents = 256 records).
*
* The FCB keeps no state of its own: F_PATH = $80 + the drive (0 ... 15).  Every read looks the entry up in the copy of the
* directory (dcache) by the name, the user and the group of the record (rec >> 8 = the entry: EXM 1); the last lookup is
* kept (lk*) so a sequential read scans the directory once per 32K.

IMOFF    equ   $4000             the directory: the first byte after the reserved tracks
IMDIR    equ   4096              the size of the directory (128 entries)

* ------------------------------------------------------------------
* A = the drive byte of an FCB (0 = the current drive, 1 ... 16, '?' = the current drive) -> A = the OS-9 path of the
* image of that drive, carry clear;  carry set: the drive is not an image drive.  X Y B are changed.
imgdrv   tsta
         beq   id0
         cmpa  #'?'
         beq   id0
         deca
         anda  #$0F
         bra   id1
id0      lda   curdrv,u
id1      inca                        drive + 1, as in drvtab
         leax  drvtab,u
         leay  drvimg,u
         ldb   #NDRV
id2      cmpa  ,x
         beq   id3
         leax  DRVSZ,x
         leay  1,y
         decb
         bne   id2
idno     orcc  #1
         rts
id3      lda   ,y
         beq   idno
         andcc #$FE
         rts

* A = 0 ... 15: the drive of the FCB (0 and '?' = the current drive)
fcbdrv   lda   fcb+F_DR,u
         beq   fd0
         cmpa  #'?'
         beq   fd0
         deca
         anda  #$0F
         rts
fd0      lda   curdrv,u
         rts

* the directory of the image A (path) into dcache, unless it is there.  Carry set: it cannot be read.  A is kept.
dload    cmpa  dcpath,u
         beq   dl9
         sta   dcpath,u
         clr   lkpath,u
         pshs  a
         ldx   #0
         pshs  u
         ldu   #IMOFF
         os9   I$Seek
         puls  u
         bcs   dlerr
         lda   ,s
         leax  dcache,u
         ldy   #IMDIR
         os9   I$Read
         bcs   dlerr
         cmpy  #IMDIR
         bne   dlerr
         puls  a
dl9      andcc #$FE
         rts
dlerr    clr   dcpath,u
         puls  a
         orcc  #1
         rts

* D = the extent number of the entry Y: s2 * 32 + ex
egrpx    lda   14,y
         anda  #$3F
         ldb   #32
         mul
         pshs  d
         ldb   12,y
         andb  #$1F
         clra
         addd  ,s++
         rts

* imgrp = the group (the entry: extent number >> 1) of the FCB;  imany = 1 when its ex is '?'
fcbgrp   clr   imany,u
         lda   fcb+F_EX,u
         cmpa  #'?'
         bne   fg1
         inc   imany,u
fg1      lda   fcb+F_S2,u
         anda  #$3F
         ldb   #32
         mul
         pshs  d
         ldb   fcb+F_EX,u
         andb  #$1F
         clra
         addd  ,s++
         std   tmp16,u               the extent number of the FCB (fx: used by imgopen)
         lsra
         rorb
         std   imgrp,u
         rts

* does the entry Y match?  the user (curuser), the name (srchpat, '?' = any character, the attribute bits of the entry are
* not compared) and, unless imany, the group imgrp.  Carry clear: it does.  Y is kept.
emat     lda   ,y
         cmpa  curuser,u
         bne   emno
         leax  1,y
         pshs  y
         leay  srchpat,u
         ldb   #11
em1      lda   ,y+
         cmpa  #'?'
         beq   em2
         pshs  a
         lda   ,x
         anda  #$7F
         cmpa  ,s+
         bne   em3
em2      leax  1,x
         decb
         bne   em1
         puls  y
         tst   imany,u
         bne   emyes
         bsr   egrpx
         lsra
         rorb
         cmpd  imgrp,u
         bne   emno
emyes    andcc #$FE
         rts
em3      puls  y
emno     orcc  #1
         rts

* the next entry from imsi on that matches: Y = the entry, imsi = its index + 1.  Carry set: none
escan    lda   imsi,u
         cmpa  #128
         bhs   esno
         inc   imsi,u
         ldb   #32
         mul
         leay  dcache,u
         leay  d,y
         bsr   emat
         bcs   escan
         andcc #$FE
         rts
esno     orcc  #1
         rts

* X (high word) : tmp16 (low word) = the position in the image of the record tmp8b (0 ... 15) of the block tmp8
* = IMOFF + block * 2048 + record * 128
imgpos   ldb   tmp8,u
         lsrb
         lsrb
         lsrb
         lsrb
         lsrb
         clra
         tfr   d,x                   X = block >> 5
         lda   tmp8,u
         anda  #31
         lsla
         lsla
         lsla                        A = the high byte of (block & 31) << 11
         ldb   tmp8b,u
         lsrb                        B = record >> 1, carry = record & 1 (ORA, PSHS and LDB keep the carry)
         pshs  b
         ora   ,s+
         ldb   #0
         bcc   ip1
         ldb   #$80
ip1      addd  #IMOFF
         bcc   ip2
         leax  1,x
ip2      std   tmp16,u
         rts

* ------------------------------------------------------------------
* read the record rec of the image file of the FCB (F_PATH = $80 + drive) into the DMA buffer.  Carry set: the end of
* the file (no entry, the record is behind the records of the entry, or no block).
imgrd    lda   fcb+F_PATH,u
         anda  #$0F
         inca
         lbsr  imgdrv
         lbcs  ir_eof
         sta   impath,u
         lbsr  dload
         lbcs  ir_eof
         lbsr  loadpat               srchpat = the name of the FCB
         clr   imany,u
         clra
         ldb   rec,u                 the group = rec >> 8 (an entry holds 256 records)
         std   imgrp,u
         lda   lkpath,u              the entry of the last lookup?
         cmpa  impath,u
         bne   ir_scan
         ldd   lkgrp,u
         cmpd  imgrp,u
         bne   ir_scan
         lda   lkuser,u
         cmpa  curuser,u
         bne   ir_scan
         leax  lkname,u
         leay  srchpat,u
         ldb   #11
ir_c1    lda   ,x+
         cmpa  ,y+
         bne   ir_scan
         decb
         bne   ir_c1
         ldy   lkent,u
         bra   ir_have
ir_scan  clr   imsi,u
         lbsr  escan
         lbcs  ir_eof
         sty   lkent,u
         ldd   imgrp,u
         std   lkgrp,u
         lda   curuser,u
         sta   lkuser,u
         lda   impath,u
         sta   lkpath,u
         pshs  y
         leax  srchpat,u
         leay  lkname,u
         ldb   #11
ir_c2    lda   ,x+
         sta   ,y+
         decb
         bne   ir_c2
         puls  y
* the records of the entry: (ex & 1) * 128 + rc;  the record in the entry: rec & 255
ir_have  ldb   15,y
         clra
         std   tmp16,u
         lda   12,y
         anda  #1
         beq   ir_n1
         ldd   tmp16,u
         addd  #128
         std   tmp16,u
ir_n1    ldb   rec+1,u
         clra
         cmpd  tmp16,u
         bhs   ir_eof
         ldb   rec+1,u               the block: AL[record >> 4]
         lsrb
         lsrb
         lsrb
         lsrb
         addb  #16
         lda   b,y
         beq   ir_eof
         sta   tmp8,u
         ldb   rec+1,u
         andb  #15
         stb   tmp8b,u
         lbsr  imgpos
         lda   impath,u
         pshs  u
         ldu   tmp16,u
         os9   I$Seek
         puls  u
         bcs   ir_eof
         lda   impath,u
         leax  sect,u
         ldy   #128
         os9   I$Read
         bcs   ir_eof
         cmpy  #128
         bne   ir_eof
         lbsr  ptrdma
         leax  sect,u
         ldy   #128
         lbsr  wrsub
         andcc #$FE
         rts
ir_eof   orcc  #1
         rts

* ------------------------------------------------------------------
* 15 open on an image drive (A = the path): the first entry that matches (a wildcard name too: the name of the entry goes
* into the FCB).  rc as CP/M 2.2: the extent of the FCB below the one of the entry = 128 (full), the same = rc, above = 0.
imgopen  sta   impath,u
         lbsr  dload
         lbcs  fo_err
         lbsr  loadpat
         lbsr  fcbgrp                imgrp, imany, tmp16 = the extent number of the FCB
         ldd   tmp16,u
         std   posu,u
         clr   imsi,u
         lbsr  escan
         lbcs  fo_err
         pshs  y
         leax  1,y
         leay  fcb+F_NAME,u
         ldb   #11
io1      lda   ,x+
         sta   ,y+
         decb
         bne   io1
         puls  y
         lbsr  egrpx                 D = the extent number of the entry
         cmpd  posu,u
         beq   io_eq
         bhi   io_full               the entry is behind the extent of the FCB: that extent is full
         clrb
         bra   io_rc
io_full  ldb   #128
         bra   io_rc
io_eq    ldb   15,y
io_rc    stb   fcb+F_RC,u
         leax  fcb+16,u              the allocation map: our own use (F_PATH, F_SLOT = 0, F_TSLOT = 0)
         ldb   #16
io2      clr   ,x+
         decb
         bne   io2
         lbsr  fcbdrv
         ora   #$80
         sta   fcb+F_PATH,u
         clr   fcb+F_CR,u
         lbra  putfcb

* ------------------------------------------------------------------
* 17 search first on an image drive (A = the path).  The drive '?' gives every entry (deleted ones too), as CP/M 2.2.
* The result is the directory record (4 entries) with the entry, in the DMA buffer;  A = the entry in it (0 ... 3).
imgsf    sta   impath,u
         lda   fcb+F_DR,u
         sta   srchdr,u
         lda   impath,u
         lbsr  dload
         lbcs  fo_err
         tst   srchdir,u             a search of an OS-9 directory left open: close it
         beq   ims1
         lda   srchdir,u
         os9   I$Close
         clr   srchdir,u
ims1     lbsr  loadpat
         lbsr  fcbgrp
         clr   imsi,u
         lda   #1
         ldb   fcb+F_DR,u
         cmpb  #'?'
         bne   ims2
         lda   #2
ims2     sta   imsrch,u
         lda   impath,u
         sta   imspath,u
* 18 search next (imsrch != 0)
imgsn    lda   imspath,u             (another call may have loaded the directory of another drive)
         lbsr  dload
         bcs   is_end
         lda   imsrch,u
         cmpa  #2
         beq   isall
         lbsr  escan
         bcs   is_end
         bra   isret
isall    lda   imsi,u
         cmpa  #128
         bhs   is_end
         inc   imsi,u
isret    lda   imsi,u                the record of the entry imsi - 1
         deca
         pshs  a
         anda  #$FC
         ldb   #32
         mul
         pshs  d
         lbsr  ptrdma
         puls  d
         leax  dcache,u
         leax  d,x
         ldy   #128
         lbsr  wrsub
         puls  a
         anda  #3
         sta   r_al,u
         lbra  retA
is_end   clr   imsrch,u
         lbra  fo_err

* ------------------------------------------------------------------
* 35 compute file size on an image drive (A = the path): the largest extent number * 128 + rc of the entries of the file
imgfs    sta   impath,u
         lbsr  dload
         lbcs  fo_err
         lbsr  loadpat
         lda   #1
         sta   imany,u
         clr   imsi,u
         ldd   #0
         std   posu,u
         clr   tmp8,u
ifs1     lbsr  escan
         bcs   ifs9
         inc   tmp8,u
         lbsr  egrpx
         ldx   #7
ifs2     lslb
         rola
         leax  -1,x
         bne   ifs2
         addb  15,y
         adca  #0
         cmpd  posu,u
         bls   ifs1
         std   posu,u
         bra   ifs1
ifs9     tst   tmp8,u
         lbeq  fo_err
         ldd   posu,u
         stb   fcb+F_R0,u
         sta   fcb+F_R1,u
         clr   fcb+F_R2,u
         lbra  putfcb

* ------------------------------------------------------------------
* 27 the allocation vector of an image drive (A = the path): the directory blocks and the blocks of every entry in use
imgav    lbsr  dload
         lbcs  fa_no
         leax  cbuf,u
         ldb   #0
iv1      clr   ,x+
         decb
         bne   iv1
         lda   #$C0                  blocks 0 and 1: the directory
         sta   cbuf,u
         leay  dcache,u
iv2      lda   ,y
         cmpa  #15
         bhi   iv5                   deleted ($E5) or not a file
         ldb   #16
         stb   tmp8,u
         leax  16,y
iv3      ldb   ,x+
         beq   iv4
         pshs  x
         lbsr  avset
         puls  x
iv4      dec   tmp8,u
         bne   iv3
iv5      leay  32,y
         leax  dcache+IMDIR,u
         pshs  x
         cmpy  ,s++
         blo   iv2
         lbra  fa7

* set the bit of the block B in cbuf (bit 7 of byte 0 = block 0)
avset    pshs  b
         lsrb
         lsrb
         lsrb
         leax  cbuf,u
         abx
         lda   ,s+
         anda  #7
         ldb   #$80
av1      tsta
         beq   av2
         lsrb
         deca
         bra   av1
av2      orb   ,x
         stb   ,x
         rts

* 29 the R/O vector: one bit per image drive (bit 0 = A)
imgrov   ldd   #0
         std   tmp16,u
         leax  drvtab,u
         leay  drvimg,u
         lda   #NDRV
         sta   tmp8,u
rv1      tst   ,y+
         beq   rv4
         ldb   ,x                    the drive + 1
         beq   rv4
         decb
         pshs  x
         ldx   #1
rv2      tstb
         beq   rv3
         pshs  b
         tfr   x,d
         lslb
         rola
         tfr   d,x
         puls  b
         decb
         bra   rv2
rv3      tfr   x,d
         ora   tmp16,u
         orb   tmp16+1,u
         std   tmp16,u
         puls  x
rv4      leax  DRVSZ,x
         dec   tmp8,u
         bne   rv1
         ldd   tmp16,u
         sta   r_bh,u
         stb   r_bl,u
         stb   r_al,u
         rts

* 31: the disk parameter block of an image drive (the Z80 reads it: little endian)
dpbimg   fcb   32,0                  SPT: 32 records of 128 per track (16 sectors of 256)
         fcb   4,15,1                BSH, BLM: blocks of 2K;  EXM 1 (DSM < 256)
         fcb   151,0                 DSM
         fcb   127,0                 DRM
         fcb   $C0,$00               AL0, AL1: blocks 0 and 1 are the directory
         fcb   0,0                   CKS
         fcb   4,0                   OFF: 4 tracks (16384 bytes)

* X = the DPB of the current drive (dpbtab, or dpbimg for an image drive).  lin is kept.
dpbsel   clra
         lbsr  imgdrv
         leax  dpbtab,pcr
         bcs   ds9
         leax  dpbimg,pcr
ds9      rts
