* SPDX-License-Identifier: MIT
* xlink_v0.1.asm  版: 0.1  作成: 2026-12-12
********************************************************************
* xlink - Z80 ボード（案 Z2）の OS-9 Level 2 デバイス・ドライバ（窓版）
*   設計: docs/FM11AD2P_z80bd_sw6809_design_v0.2.md
*   元: Matenro os9/xlink/xlink.asm（MIT）。F$AlHRAM と SMMU をやめ、窓（$FDB0-$FDBF）で Z80 の 64KB を読み書きする。
*
* 記述子 x0（x0_v0.1.asm）、ファイル・マネージャ SCF、ポート $0F:$FDB0。
*
* Z80 ボードのレジスタ（V.PORT = CTL）:
*   +0 CTL  bit0 RUN, bit1 HOLD, bit4 IEN, 書き bit7=1 で Z80 をリセット
*   +1 STAT bit0 s2m_pend(ドアベル), bit1 m2s_pend, bit2 HALT, bit3 動作中, bit4 窓が使用中。書くと s2m_pend を消す
*   +2 ID   $01
*   +3 WAH  +4 WAL  窓の番地（書くと先読み開始）  +5 WDAT  読み/書き（番地 +1）
*
* GetStat（I$GetStt）:
*   $B0 SS.XInfo  R$A = ID, R$X = 一度に動かす最大長, R$U = ドアベル割り込みの回数
*   $B1 SS.XWait  ドアベル待ち。R$X = 時間切れ(tick、0 = 100)。R$A = 1 ドアベル、0 時間切れ
*   $B6 SS.XMbox  S2M（Z80 → 6809）を読む: R$X = 番号 0-3、R$A = 値
*   $B4 SS.XGet   Z80 のメモリ → ユーザー: R$U = Z80 の番地、R$X = ユーザーのバッファ、R$Y = 長さ
* SetStat（I$SetStt）:
*   $B2 SS.XCtl   R$Y の下位 1 バイトを CTL に書く（SetStat では R$A はパス番号）
*   $B3 SS.XPut   ユーザー → Z80 のメモリ: R$U = Z80 の番地、R$X = ユーザーのバッファ、R$Y = 長さ
*   $B5 SS.XAck   STAT に書いてドアベルを確認応答する
*   $B6 SS.XMbox  M2S（6809 → Z80）を書く: R$X = 番号 0-3、R$Y = 値（下位 1 バイト）
*   $B7 SS.XRing  ID/DOOR（+2）に R$Y の下位 1 バイトを書く（bit7 = 0 で Z80 の INT、bit7 = 1 で NMI）
* Read / Write は使わない。
********************************************************************

         nam   xlink
         ttl   Cross link driver (Z80 board window)

         ifp1
         use   defsfile_v0.1
         endc

Revision equ   1
SS.XInfo equ   $B0
SS.XWait equ   $B1
SS.XCtl  equ   $B2
SS.XPut  equ   $B3
SS.XGet  equ   $B4
SS.XAck  equ   $B5
SS.XMbox equ   $B6
SS.XRing equ   $B7
CHUNK    equ   64                一度に動かす長さ（static の buf と同じ）
WTMO     equ   20000             窓の待ちの回数

         org   V.SCF
waitpid  rmb   1                 SS.XWait で寝ているプロセス（0 = なし）
irqcnt   rmb   2                 処理したドアベル割り込みの数
xid      rmb   1
tmp      rmb   2
zad      rmb   2                 Z80 の番地
uptr     rmb   2                 ユーザーのバッファ
cnt      rmb   2                 残りの長さ
nn       rmb   2                 今回の長さ
utask    rmb   1                 ユーザーのタスク番号
buf      rmb   CHUNK
PST      equ   .

         mod   PEND,PNAM,Drivr+Objct,Reent+Revision,PENT,PST
         fcb   READ.+WRITE.
PNAM     fcs   /xlink/
         fcb   Revision

PENT     lbra  INIT
         lbra  READ
         lbra  WRITE
         lbra  GETSTA
         lbra  PUTSTA
         lbra  TERM

IRQPckt  fcb   0                 flip
         fcb   1                 mask: STAT bit0 = Z80 のドアベル
         fcb   $05               priority

* ------------------------------------------------------------------
INIT     clr   waitpid,u
         clr   irqcnt,u
         clr   irqcnt+1,u
         ldx   V.PORT,u
         lda   2,x               ID
         cmpa  #1
         bne   noxlink
         sta   xid,u
         clr   ,x                Z80 をリセットに保つ。割り込みなし
         ldd   V.PORT,u
         addd  #1                STAT
         leax  IRQPckt,pcr
         leay  IRQSvc,pcr
         os9   F$IRQ
         bcs   in_err
         clrb
         rts
in_err   coma
         rts
noxlink  comb
         ldb   #E$Unit
         rts

* ------------------------------------------------------------------
* ドアベルの割り込み: IEN を落とし（待っているプロセスが入れ直す）、プロセスを起こす
IRQSvc   ldx   V.PORT,u
         lda   ,x
         bita  #$10              IEN?
         beq   notmine           IEN なしで立つドアベルは、この割り込みではない
         anda  #$EF
         sta   ,x
         ldd   irqcnt,u
         addd  #1
         std   irqcnt,u
         lda   waitpid,u
         beq   mine
         clr   waitpid,u
         ldb   #1                S$Wake
         os9   F$Send
mine     clrb
         rts
notmine  comb
         rts

* ------------------------------------------------------------------
READ     comb
         ldb   #E$UnkSVC
         rts
WRITE    comb
         ldb   #E$UnkSVC
         rts

GETSTA   ldx   PD.Rgs,y
         lda   R$B,x
         cmpa  #SS.EOF
         beq   gs_ok
         cmpa  #SS.XInfo
         beq   gs_info
         cmpa  #SS.XWait
         beq   gs_wait
         cmpa  #SS.XGet
         lbeq  gs_get
         cmpa  #SS.XMbox
         beq   gs_mbox
         comb
         ldb   #E$UnkSVC
         rts
gs_ok    clrb
         rts
gs_mbox  ldd   R$X,x
         andb  #3
         ldx   V.PORT,u
         leax  12,x              S2M0
         lda   b,x
         ldx   PD.Rgs,y
         sta   R$A,x
         clrb
         rts
gs_info  ldd   irqcnt,u
         std   R$U,x
         lda   xid,u
         sta   R$A,x
         ldd   #CHUNK
         std   R$X,x
         clrb
         rts
gs_wait  ldd   R$X,x
         bne   gw0
         ldd   #100
gw0      std   tmp,u             残りの tick
gw1      ldx   V.PORT,u
         lda   1,x
         bita  #1
         bne   gw_got
         lda   ,x                IEN を入れてから眠る（取りこぼしても最大 2 tick）
         ora   #$10
         sta   ,x
         lda   PD.CPR,y
         sta   waitpid,u
         pshs  y
         ldx   #2
         os9   F$Sleep
         puls  y
         clr   waitpid,u
         ldd   tmp,u
         subd  #2
         bls   gw_to
         std   tmp,u
         bra   gw1
gw_got   lda   #1
         bra   gw_ret
gw_to    clra
gw_ret   ldx   PD.Rgs,y
         sta   R$A,x
         clrb
         rts

* ------------------------------------------------------------------
PUTSTA   ldx   PD.Rgs,y
         lda   R$B,x
         cmpa  #SS.XCtl
         beq   ps_ctl
         cmpa  #SS.XAck
         beq   ps_ack
         cmpa  #SS.XPut
         lbeq  ps_put
         cmpa  #SS.XMbox
         beq   ps_mbox
         cmpa  #SS.XRing
         beq   ps_ring
         cmpa  #SS.Open
         beq   ps_ok
         cmpa  #SS.Close
         beq   ps_ok
         comb
         ldb   #E$UnkSVC
         rts
ps_ok    clrb
         rts
ps_ctl   ldd   R$Y,x
         tfr   b,a
         ldx   V.PORT,u
         sta   ,x
         clrb
         rts
ps_mbox  ldd   R$X,x
         andb  #3
         pshs  b
         ldd   R$Y,x
         tfr   b,a
         ldx   V.PORT,u
         leax  8,x               M2S0
         ldb   ,s+
         sta   b,x
         clrb
         rts
ps_ring  ldd   R$Y,x
         tfr   b,a
         ldx   V.PORT,u
         sta   2,x
         clrb
         rts
ps_ack   ldx   V.PORT,u
         clr   1,x               何を書いても s2m_pend が消える
         clrb
         rts

* ------------------------------------------------------------------
* 窓の使用中（STAT bit4）が 0 になるのを待つ。X = ポート。出口: C = 1 は時間切れ
wwait    pshs  d
         ldd   #WTMO
ww1      lda   1,x
         bita  #$10
         beq   ww9
         subd  #1
         bne   ww1
         puls  d
         orcc  #1
         rts
ww9      puls  d
         andcc #$FE
         rts

* 窓の番地 zad,u を WAH/WAL に書く（先読みが始まる）
wsetad   ldx   V.PORT,u
         lbsr  wwait
         bcs   wsa9
         lda   zad,u
         sta   3,x
         lda   zad+1,u
         sta   4,x
         andcc #$FE
wsa9     rts

* R$U、R$X、R$Y を static に取り込み、ユーザーのタスク番号を求める
getargs  ldx   PD.Rgs,y
         ldd   R$U,x
         std   zad,u
         ldd   R$X,x
         std   uptr,u
         ldd   R$Y,x
         std   cnt,u
         ldx   >D.Proc            直接ページに頼らない（純正の VTerm も拡張アドレス）
         lda   P$Task,x
         sta   utask,u
         rts

* 今回の長さ nn,u = min(cnt, CHUNK)。出口: Z = 1 なら残りなし
nextn    ldd   cnt,u
         beq   nn9
         cmpd  #CHUNK
         bls   nn1
         ldd   #CHUNK
nn1      std   nn,u
         andcc #$FB              Z = 0
nn9      rts

* nn,u バイトを Move: A = 元のタスク、B = 先のタスク、X = 元、Y = 先（呼び出し側の約束）。
* F$Move の引数は X = 元、Y = 長さ、U = 先（純正 VTerm と同じ）なので、ここで入れ替える
domove   pshs  u                 static を保存
         pshs  y                 先
         ldy   nn,u              長さ（U はまだ static）
         puls  u                 U = 先
         os9   F$Move
         puls  u                 static を戻す（puls は C を変えない）
         rts

* 今回ぶん進める
advance  ldd   uptr,u
         addd  nn,u
         std   uptr,u
         ldd   cnt,u
         subd  nn,u
         std   cnt,u
         ldd   zad,u
         addd  nn,u
         std   zad,u
         rts

* ユーザー → Z80
ps_put   pshs  y               Y（パス記述子）を壊さず返す
         lbsr  getargs
         lbsr  wsetad
         bcs   w_err
pp1      lbsr  nextn
         beq   w_ok
         lda   utask,u
         ldb   >D.SysTsk
         ldx   uptr,u
         leay  buf,u
         lbsr  domove
         bcs   w_ret
         ldx   V.PORT,u
         leay  buf,u
         ldb   nn+1,u
pp2      lbsr  wwait
         bcs   w_err
         lda   ,y+
         sta   5,x
         decb
         bne   pp2
         lbsr  advance
         bra   pp1

* Z80 → ユーザー
gs_get   pshs  y
         lbsr  getargs
         lbsr  wsetad
         bcs   w_err
gg1      lbsr  nextn
         beq   w_ok
         ldx   V.PORT,u
         leay  buf,u
         ldb   nn+1,u
gg2      lbsr  wwait
         bcs   w_err
         lda   5,x
         sta   ,y+
         decb
         bne   gg2
         lda   >D.SysTsk
         ldb   utask,u
         leax  buf,u
         ldy   uptr,u
         lbsr  domove
         bcs   w_ret
         lbsr  advance
         bra   gg1

w_ok     clrb
w_ret    puls  y                 （puls は C を変えない）
         rts
w_err    comb
         ldb   #E$NotRdy
         puls  y
         rts

* ------------------------------------------------------------------
TERM     ldx   V.PORT,u
         lda   ,x                Z80 は止めない（xrun が終わっても走り続ける）。割り込みの許可だけ落とす
         anda  #$EF
         sta   ,x
         ldd   V.PORT,u
         addd  #1
         ldx   #0
         leay  IRQSvc,pcr
         os9   F$IRQ
         clrb
         rts

         emod
PEND     equ   *
         end
