* ftail_v0.1.asm  版: 0.1  作成: 2026-12-12  ライセンス: MIT（2026-12-12 修正: SS.Size で U が壊れていた）
* ftail ファイル [バイト数]   ファイルの末尾（既定 1500 バイト）を標準出力へ。cpm -d の記録の確認用
         nam   ftail
         ttl   Show the tail of a file
         ifp1
         use   defsfile_v0.1
         endc
tylg     set   Prgrm+Objct
atrv     set   ReEnt+rev
rev      set   $00
         mod   eom,name,tylg,atrv,start,size
         org   0
path     rmb   1
sizeh    rmb   2
sizel    rmb   2
buf      rmb   128
         rmb   200
size     equ   .
name     fcs   /ftail/
start    lda   #READ.
         os9   I$Open
         bcs   bad
         sta   path,u
         ldb   #SS.Size
         pshs  u                 SS.Size は U に下位を返す（U はデータ領域）: 退避する
         os9   I$GetStt          X = size high, U = size low
         tfr   u,d               D = size low（TFR と PULS は CC を変えない）
         puls  u
         bcs   bad
         stx   sizeh,u
         std   sizel,u
         subd  #1500
         std   sizel,u
         bcc   seek
         ldd   sizeh,u
         subd  #1
         std   sizeh,u
         bcc   seek
         clr   sizeh,u
         clr   sizeh+1,u
         clr   sizel,u
         clr   sizel+1,u
seek     lda   path,u
         ldx   sizeh,u
         pshs  u
         ldu   sizel,u
         os9   I$Seek
         puls  u
loop     lda   path,u
         leax  buf,u
         ldy   #128
         os9   I$Read
         bcs   done
         lda   #1
         leax  buf,u
         os9   I$Write
         bra   loop
done     clrb
         os9   F$Exit
bad      os9   F$Exit
         emod
eom      equ   *
         end
