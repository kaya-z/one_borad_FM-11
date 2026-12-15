* rtitest_v0.1.asm  版: 0.1  作成: 2026-12-13  ライセンス: MIT
* RTI の後の CC の試験（OS-9 がプロセスを始めるときと同じ操作）。ブート ROM として動かす。
* 1) E=1 の割り込みフレーム（12 バイト、CC=$80）を作って RTI し、直後に TFR CC を読む（期待 $80）
* 2) E=0 のフレーム（3 バイト、CC=$00）で RTI（期待 $00）
* 結果は RS-232C から 3 バイト: A3（印）、1) の CC、2) の CC
         org   $5000
start    orcc  #$50
         lds   #$0F00
         clra
         sta   $FD07
         sta   $FD07
         sta   $FD07
         lda   #$40
         sta   $FD07
         lda   #$4E
         sta   $FD07
         lda   #$37
         sta   $FD07
         lda   $FD06
         lda   #$A3
         bsr   put
* 1) E=1 のフレーム
         leas  -12,s
         lda   #$80
         sta   0,s
         clr   1,s
         clr   2,s
         clr   3,s
         clr   4,s
         clr   5,s
         clr   6,s
         clr   7,s
         clr   8,s
         clr   9,s
         ldd   #t1
         std   10,s
         rti
t1       tfr   cc,b
         tfr   b,a
         bsr   put
* 2) E=0 のフレーム
         leas  -3,s
         clr   0,s
         ldd   #t2
         std   1,s
         rti
t2       tfr   cc,a
         bsr   put
done     bra   done
put      ldb   $FD07
         bitb  #1
         beq   put
         sta   $FD06
         rts
         org   $5FFE
         fdb   $5000
