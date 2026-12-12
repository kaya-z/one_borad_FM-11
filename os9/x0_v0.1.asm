* SPDX-License-Identifier: MIT
* x0_v0.1.asm  版: 0.1  作成: 2026-12-12
* x0 - xlink ドライバ（xlink_v0.1.asm）のデバイス記述子。Z80 ボード（拡張 I/O の窓 $FDB0-$FDBF）用。
* 純正 OS-9 L2 の記述子（/DEFS/SOURCE/Mouse、Term）と同じ書式: IOBlock = $0F、番地 = $FDB0。
* 元: Matenro os9/xlink/x0.asm（MIT）。番地を $FFCA から $FDB0 に変えた。
         ifp1
         use   defsfile_v0.1
         endc

         nam   x0
         ttl   Cross link descriptor (Z80 board window)

         mod   XEND,XNAM,DEVIC+OBJCT,REENT+1,XMGR,XDRV
         fcb   UPDAT.            read/write
         fcb   $0F               IOBlock (MSB of the port address)
         fdb   $FDB0             port address: CTL of the Z80 board
         fcb   XNAM-*-1          option byte count
         fcb   DT.SCF            SCF device
         fcb   $00,$00,$00,$00,$00,$00,$00
         fcb   24
         fcb   $08,$18,$0D,$1B,$04,$01,$17,$03,$05,$08,$07
         fcb   $00,$00
         fdb   XNAM
         fdb   $0000
XNAM     fcs   "x0"
XMGR     fcs   "SCF"
XDRV     fcs   "xlink"
         emod
XEND     equ   *
         end
