* rsloop_v0.1.asm  版: 0.1  作成: 2026-12-13  ライセンス: MIT
* RS-232C ch0（8251、$FD06 データ / $FD07 制御・状態）のループバック試験プログラム（ブート ROM の代わり、$5000）。
* 8251 を初期化して A3 を送り、受信を待ち、状態とデータを読み、同じ TX から (状態, データ) の順に送り返す。スタックは使わない。
         org   $5000
start    orcc  #$50
         clra
         sta   $FD07
         sta   $FD07
         sta   $FD07
         lda   #$40
         sta   $FD07            内部リセット
         lda   #$4E
         sta   $FD07            モード: 8N1 x16
         lda   #$37
         sta   $FD07            コマンド: TxEN RxEN DTR RTS ER
         lda   $FD06            古い受信データを捨てる
         lda   #$A3
         sta   $FD06            A3 を送る
         ldx   #6000            送受信が終わるまで待つ
w1       leax  -1,x
         bne   w1
         lda   $FD07            状態（RxRDY は bit1）
         tfr   a,dp
         ldb   $FD06            データ
p1       lda   $FD07            TxRDY（bit0）を待つ
         bita  #1
         beq   p1
         tfr   dp,a
         sta   $FD06            状態を送り返す
p2       lda   $FD07
         bita  #1
         beq   p2
         stb   $FD06            データを送り返す
done     bra   done
         org   $5FFE
         fdb   $5000            リセット・ベクタ（ROM の $FFE-$FFF）
