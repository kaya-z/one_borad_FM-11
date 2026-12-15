* cpmimg_v0.2.asm  版: 0.2（段階 2: 書き込み）/ 旧 0.1  作成: 2026-12-15  ライセンス: MIT
* cpm のイメージのドライブ（cpm -i=B:/d1/CPM2D00.IMG）。
* FM-11 の CP/M の 2D ディスク・イメージ（327,680 B）を、
* OS-9 のふつうのファイルとして開き、CP/M のファイル・システムを読む。
* 段階 1: 読み出し。段階 2（v0.2）: -w のとき書き込み（作る・書く・削除・名前変更・属性）。ディレクトリは書き通し、順序は中身 → 項目。
* 設計: docs/FM11AD2P_cpm_fd1_image_study_v0.3.md §10
* 参照モデル: tools/cpmimg_v0.2.py（読み出しと check）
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
* the entry of the file (srchpat, curuser) and the group imgrp (imany = 0) of the image impath (its directory is in dcache).
* Y = the entry, carry clear;  carry set: there is none.  The last lookup is kept (lk*): a sequential read scans once per 32K.
ilook    lda   lkpath,u
         cmpa  impath,u
         bne   il_scan
         ldd   lkgrp,u
         cmpd  imgrp,u
         bne   il_scan
         lda   lkuser,u
         cmpa  curuser,u
         bne   il_scan
         leax  lkname,u
         leay  srchpat,u
         ldb   #11
il_c1    lda   ,x+
         cmpa  ,y+
         bne   il_scan
         decb
         bne   il_c1
         ldy   lkent,u
         andcc #$FE
         rts
il_scan  clr   imsi,u
         lbsr  escan
         bcs   il9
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
il_c2    lda   ,x+
         sta   ,y+
         decb
         bne   il_c2
         puls  y
         andcc #$FE
il9      rts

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
         lbsr  ilook
         lbcs  ir_eof
* the records of the entry: (ex & 1) * 128 + rc;  the record in the entry: rec & 255
         ldb   15,y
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
         lbsr  avbuild
         lbra  fa7

* the allocation vector of the image impath (its directory is in dcache) into cbuf
avbuild  leax  cbuf,u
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
         rts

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
         tst   imgw,u                v0.2: -w: the images can be written
         bne   rv9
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
rv9      ldd   tmp16,u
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

* ==================================================================
* v0.2: writing (-w).  The directory is written through: an entry that changed goes to the image at once (32 bytes).
* The order of a record write: the data first, then the entry (AL, RC, a new entry), so that the directory never points to
* data that was not written.

* the first free entry (the first byte $E5) of dcache.  Y = the entry, carry clear;  carry set: the directory is full
efree    leay  dcache,u
         ldb   #128
ef1      lda   ,y
         cmpa  #$E5
         beq   ef9
         leay  32,y
         decb
         bne   ef1
         orcc  #1
         rts
ef9      andcc #$FE
         rts

* the entry Y of dcache is written to the image impath.  Carry set: an OS-9 error (B).  Y is lost.
dirw     pshs  y
         tfr   y,d
         leax  dcache,u
         pshs  x
         subd  ,s++                  D = the offset of the entry in the directory
         addd  #IMOFF
         std   tmp16,u
         lda   impath,u
         ldx   #0
         pshs  u
         ldu   tmp16,u
         os9   I$Seek
         puls  u
         bcs   dw_e
         puls  x                     the entry
         lda   impath,u
         ldy   #32
         os9   I$Write
         rts
dw_e     leas  2,s
         rts

* the entry Y becomes the first entry (the extent 2 * imgrp, no records, no blocks) of the file srchpat of the user curuser
emake    pshs  y
         lda   curuser,u
         sta   ,y+
         leax  srchpat,u
         ldb   #11
em_n     lda   ,x+
         sta   ,y+
         decb
         bne   em_n
         ldd   imgrp,u
         lslb
         rola                        D = the extent number
         pshs  d
         andb  #$1F
         stb   ,y+                   EX
         clr   ,y+                   S1
         puls  d
         lsrb
         lsrb
         lsrb
         lsrb
         lsrb
         lsla
         lsla
         lsla
         pshs  a
         orb   ,s+
         stb   ,y+                   S2 = the extent number >> 5
         clr   ,y+                   RC
         ldb   #16
em_z     clr   ,y+
         decb
         bne   em_z
         puls  y
         rts

* the first free block (2 ... 151) of the allocation vector in cbuf.  A = the block, carry clear;  carry set: none
allocblk lda   #2
alb1      tfr   a,b
         lsrb
         lsrb
         lsrb
         leax  cbuf,u
         abx
         pshs  a
         anda  #7
         ldb   #$80
alb2      tsta
         beq   alb3
         lsrb
         deca
         bra   alb2
alb3      puls  a
         bitb  ,x
         beq   alb4
         inca
         cmpa  #152
         blo   alb1
         orcc  #1
         rts
alb4      andcc #$FE
         rts

* ------------------------------------------------------------------
* write the DMA buffer as record rec of the image file of the FCB (F_PATH = $80 + drive).  Carry set: it cannot be done
* (read only, no entry or no block free, a write error).
imgwr    tst   imgw,u
         lbeq  iw_err
         lda   fcb+F_PATH,u
         anda  #$0F
         inca
         lbsr  imgdrv
         lbcs  iw_err
         sta   impath,u
         lbsr  dload
         lbcs  iw_err
         lbsr  loadpat
         clr   imany,u
         clra
         ldb   rec,u                 the group = rec >> 8
         std   imgrp,u
         clr   imnew,u
         clr   imnb,u
         lbsr  ilook
         bcc   iw_have
         lbsr  efree                 no entry for the group: a free one
         lbcs  iw_err
         inc   imnew,u
iw_have  sty   imfree,u
         ldb   rec+1,u
         lsrb
         lsrb
         lsrb
         lsrb
         stb   imidx,u               the index of the block in the entry
         tst   imnew,u
         bne   iw_need
         leay  16,y
         lda   b,y
         bne   iw_got
iw_need  lbsr  avbuild               a new block
         lbsr  allocblk
         lbcs  iw_err
         inc   imnb,u
iw_got   sta   imblk,u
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
         lbcs  iw_err
         lbsr  ptrdma                the data: the DMA buffer of the guest
         leax  sect,u
         ldy   #128
         lbsr  rdsub
         lda   impath,u
         leax  sect,u
         ldy   #128
         os9   I$Write
         lbcs  iw_err
* the data is written: the entry
         ldy   imfree,u
         tst   imnew,u
         beq   iw_old
         lbsr  emake
iw_old   ldb   imidx,u
         lda   imblk,u
         leax  16,y
         sta   b,x
         ldb   rec+1,u               the records of the entry after the write: (rec & 255) + 1
         clra
         addd  #1
         std   tmp16,u
         clra                        the records that it had: (EX & 1) * 128 + RC
         ldb   15,y
         pshs  d
         lda   12,y
         anda  #1
         beq   iw_c1
         ldd   #128
         addd  ,s
         std   ,s
iw_c1    ldd   tmp16,u
         cmpd  ,s++
         bls   iw_nochg
         cmpd  #128
         bhi   iw_hi
         stb   15,y
         lda   12,y
         anda  #$FE
         sta   12,y
         bra   iw_dir
iw_hi    subd  #128
         stb   15,y
         lda   12,y
         ora   #1
         sta   12,y
         bra   iw_dir
iw_nochg tst   imnb,u
         bne   iw_dir
         tst   imnew,u
         bne   iw_dir
         andcc #$FE
         rts
iw_dir   clr   lkpath,u
         lbsr  dirw
         bcs   iw_err
         andcc #$FE
         rts
iw_err   orcc  #1
         rts

* ------------------------------------------------------------------
* 22 make on an image drive (A = the path): a new entry for the extent 0.  255 when the file is there already, the image is
* read only or the directory is full.
imgmake  sta   impath,u
         tst   imgw,u
         lbeq  fe1
         lbsr  dload
         lbcs  fo_err
         lbsr  loadpat
         clr   imany,u
         ldd   #0
         std   imgrp,u
         lbsr  ilook
         lbcc  fe1                   it is there already
         lbsr  efree
         lbcs  fe1
         lbsr  emake
         clr   lkpath,u
         lbsr  dirw
         lbcs  fo_err
         leax  fcb+16,u              the FCB as after an open: F_PATH, no records
         ldb   #16
imk1     clr   ,x+
         decb
         bne   imk1
         lbsr  fcbdrv
         ora   #$80
         sta   fcb+F_PATH,u
         clr   fcb+F_CR,u
         clr   fcb+F_EX,u
         clr   fcb+F_RC,u
         lbra  putfcb

* ------------------------------------------------------------------
* 19 delete on an image drive (A = the path): every entry of the file (every extent) gets $E5.  255 when there is none, or
* one of them is read only (nothing is deleted then).
imgdel   sta   impath,u
         tst   imgw,u
         lbeq  fe1
         lbsr  dload
         lbcs  fe1
         lbsr  loadpat
         lda   #1
         sta   imany,u
         clr   lkpath,u
         clr   imsi,u
         clr   tmp8,u
idl1     lbsr  escan
         bcs   idl2
         inc   tmp8,u
         tst   9,y                   t1': read only
         lbmi  fe1
         bra   idl1
idl2     tst   tmp8,u
         lbeq  fe1
         clr   imsi,u
idl3     lbsr  escan
         bcs   idl9
         lda   #$E5
         sta   ,y
         lbsr  dirw
         lbcs  fo_err
         bra   idl3
idl9     rts

* ------------------------------------------------------------------
* 23 rename on an image drive (A = the path): the new name is in the FCB at +17.  Every entry of the old name gets it.  255
* when the new name is there already, there is no old file or the image is read only.
imgren   sta   impath,u
         tst   imgw,u
         lbeq  fe1
         lbsr  dload
         lbcs  fe1
         leax  fcb+17,u              is the new name there?
         leay  srchpat,u
         ldb   #11
irn1     lda   ,x+
         anda  #$7F
         sta   ,y+
         decb
         bne   irn1
         lda   #1
         sta   imany,u
         clr   imsi,u
         lbsr  escan
         lbcc  fe1
         lbsr  loadpat               the old name
         clr   lkpath,u
         clr   imsi,u
         clr   tmp8,u
irn2     lbsr  escan
         bcs   irn9
         inc   tmp8,u
         pshs  y
         leax  fcb+17,u
         leay  1,y
         ldb   #11
irn3     lda   ,x+
         anda  #$7F
         pshs  a
         lda   ,y
         anda  #$80                  the attributes of the entry stay
         ora   ,s+
         sta   ,y+
         decb
         bne   irn3
         puls  y
         lbsr  dirw
         lbcs  fo_err
         bra   irn2
irn9     tst   tmp8,u
         lbeq  fe1
         rts

* ------------------------------------------------------------------
* 30 set file attributes on an image drive (A = the path): bit 7 of the 11 characters of the name of the FCB (t1' = R/O, t2' =
* SYS ...) goes to every entry of the file.  255 when there is none or the image is read only.
imgsat   sta   impath,u
         tst   imgw,u
         lbeq  fe1
         lbsr  dload
         lbcs  fe1
         lbsr  loadpat
         lda   #1
         sta   imany,u
         clr   lkpath,u
         clr   imsi,u
         clr   tmp8,u
isa1     lbsr  escan
         bcs   isa9
         inc   tmp8,u
         pshs  y
         leax  fcb+F_NAME,u
         leay  1,y
         ldb   #11
isa2     lda   ,y
         anda  #$7F
         pshs  a
         lda   ,x+
         anda  #$80
         ora   ,s+
         sta   ,y+
         decb
         bne   isa2
         puls  y
         lbsr  dirw
         lbcs  fo_err
         bra   isa1
isa9     tst   tmp8,u
         lbeq  fe1
         rts
