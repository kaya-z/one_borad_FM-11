* cpmdata_v0.3.asm  版: 0.3  2026-12-15
*   v0.2 から: 書き込み用の変数 imgw imnew imnb imidx imblk imfree
*   v0.1 から: イメージのドライブ（cpm -i=）の変数と、
*   ディレクトリの複写 dcache 4K を追加
* cpmdata.asm - the data area of the BDOS engine (cpm.asm: the data area of the program, bdos.asm: the work area of the caller)
         org   0
subty    rmb   1                 1 = Z80, 2 = 8088
path     rmb   1                 the program file
nsize    rmb   2
ndata    rmb   2
argp     rmb   2                 argument text
lin      rmb   3                 sub CPU linear address for rdsub / wrsub / setwin
fcblin   rmb   3
rqlin    rmb   3                 linear address of the request block
ts68     rmb   3                 CP/M-68K: text start
lt68     rmb   3                 text, data, bss sizes (24 bit)
ld68     rmb   3
lb68     rmb   3
cn68     rmb   3
ad68     rmb   3
rf68     rmb   2                 relocation flag of the header (0 = relocation words follow)
hts68    rmb   3                 text start of the header
bias68   rmb   3                 load address - text start
ls68     rmb   3                 size of the symbol table (24 bit)
rc68     rmb   3                 relocation bytes left in the file
rn68     rmb   2                 relocation bytes left in iobuf
rp68     rmb   2                 pointer into iobuf
wa68     rmb   3                 guest address of the word of the relocation word
pend5    rmb   1                 the last relocation word was type 5 (upper word of a long)
rb68     rmb   4                 a word or a long of the guest
bp68     rmb   3                 the base page of the program that is loaded
bplo68   rmb   3                 the limits of its memory (the TPA)
bphi68   rmb   3
tpal68   rmb   3                 the TPA limits that BDOS 63 gets and sets
tpah68   rmb   3
lpb68    rmb   3                 the address of a parameter block of the guest (BDOS 59, 61, 63)
dseg     rmb   2                 DMA segment (0 for the Z80)
doff     rmb   2                 DMA offset
ptrp     rmb   2                 parameter of calcptr (big endian)
ptrs     rmb   2                 segment of calcptr (big endian)
tmp8     rmb   1
tmp8b    rmb   1
tmp16    rmb   2
rec      rmb   2
posx     rmb   2
posu     rmb   2
func     rmb   1
parh     rmb   1                 request parameter DE / DX
parl     rmb   1
rds      rmb   2                 request DS (big endian)
r_al     rmb   1                 reply
r_bl     rmb   1
r_bh     rmb   1
r_ah     rmb   1
done     rmb   1                 program ended
wfail    rmb   1                 a write of the program failed (disk full): cpm leaves with status 1
stdi      rmb   1                 our own copies of the standard paths (see start)
stdo     rmb   1
stde     rmb   1
r_hi     rmb   1                 CP/M-68K: the high byte of a 24 bit result (D0.L bits 16-23; r_bh r_bl are bits 8-15 and 0-7)
srchex   rmb   1                 the extent byte of the FCB of the search ('?': every extent of a file)
sx_on    rmb   1                 more extents of the file of the last search are to come
sx_e     rmb   1                 the next extent to give
sx_n     rmb   1                 the number of extents of the file
nextblk  rmb   2                 the next free block of the directory listing (8: after the directory)
sx_recs  rmb   2                 the file size in records of 128 bytes (at most 32640)
sx_blks  rmb   2                 the blocks of 2K of the file
sx_base  rmb   2                 its first block
sx_name  rmb   11                its name
model    rmb   1                 CP/M-86: 0 = 8080 model, 1 = small model
fcb      rmb   36
pname    rmb   80
pathbuf  rmb   96
optb     rmb   1
dbg      rmb   1
xpath    rmb   1                 path of /x0 (the xlink driver), 0 = driver not loaded
keep     rmb   1                 -k: the command tail keeps its case
tooldir  rmb   48
slotp    rmb   2
tcnt     rmb   1
tlast    rmb   1
tdst     rmb   2
slots    rmb   816                  NSLOT * SLOTSZ
tnames   rmb   44                   NT * 11: the FCB name of each open text file (BDOS 23 closes the file that is renamed)
tslots   rmb   16                   NT * 4: real path, temp path, flags (bit7 used, bit1 writable, bit0 modified)
shtab    rmb   78                   NSH * SHSZ: shared paths (see above)
islib    rmb   1                    1: the engine runs in the module bdos (there is no guest memory to write tables into)
srchdr   rmb   1                    the drive byte of the FCB of the search (BDOS 17), for BDOS 18
iobyte   rmb   1                    the IOBYTE (BDOS 7 / 8)
curdrv   rmb   1                    the current drive, 0 = A (BDOS 14)
curuser  rmb   1                    the user number (BDOS 32)
pfxlen   rmb   1                    the length of drvdir
drvtab   rmb   NDRV*DRVSZ          the drives that are mapped: drive + 1 (0 = free), the path of the directory
drvdir   rmb   40                   the directory of the drive and the user area of the FCB, with a / behind
dirpath  rmb   40                   the same for the directory scans (no / at the end; "." for the current directory)
drvimg   rmb   NDRV                 v0.2: the OS-9 path of the image of each drvtab entry (0 = a directory drive)
dcpath   rmb   1                    v0.2: the image whose directory is in dcache (0 = none)
impath   rmb   1                    v0.2: the image of the call
imsrch   rmb   1                    v0.2: a search of an image drive is on (1 = by the name, 2 = every entry)
imspath  rmb   1                    v0.2: the image of the search
imsi     rmb   1                    v0.2: the next entry of the scan
imany    rmb   1                    v0.2: any extent (ex = '?')
imgrp    rmb   2                    v0.2: the group (extent number >> 1) to find
lkpath   rmb   1                    v0.2: the last lookup of imgrd: image (0 = none), group, user, name, entry
lkgrp    rmb   2
lkuser   rmb   1
lkname   rmb   11
lkent    rmb   2
imgw     rmb   1                    v0.3: -w: the images are opened for update (0 = read only)
imnew    rmb   1                    v0.3: the entry of the write is a new one
imnb     rmb   1                    v0.3: the write took a new block
imidx    rmb   1                    v0.3: the index of the block in the entry (0 ... 15)
imblk    rmb   1                    v0.3: the block of the write
imfree   rmb   2                    v0.3: the entry of the write (dcache)
clrend   equ   .                    (the data area from slots to here is cleared at the start)
tname    rmb   12
cbuf     rmb   256
cvlast   rmb   1
cvz      rmb   1
cvn      rmb   1
cvr      rmb   1
cvt      rmb   1
cvw      rmb   1
cvfl     rmb   1
srchpat  rmb   12                search first pattern
srchdir  rmb   1                 path of the directory being searched (0 = none)
srchcnt  rmb   1
dirent   rmb   32
rawf     rmb   1                 the terminal is in the raw mode (see rawon)
oldopt   rmb   32                the options of the terminal before
sect     rmb   128
iobuf    rmb   256
dcache   rmb   4096                 v0.2: the directory of an image (128 entries)
         ifne  GFXV
         use   gfxvars.inc
         endc
         rmb   256               stack
size     equ   .
