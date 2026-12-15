<!-- FM11AD2P_bringup_notes_v0.2.md  版: 0.2（v0.1 から: §4 を追加。12-11〜12-13 の実機の経過。BSRAM 衝突の修正、Z80 ボード、KANJI.IMG の第一水準、FDC_FAST=1、RS232C ループバック、デバッグ UART の沈黙）  旧: 版: 0.1  作成: 2026-12-08  改版: 2026-12-13  ライセンス: MIT -->
# 実機立ち上げ記録（ROM の取り違え、サブ ROM 起動待ち、デバッグ UART）

## 1. ROM の取り違え（重要）
- `<ROM_DIR>/boot6809.rom` は **FM-11 EX 用**のブート ROM、`subsys.rom` は SUB40205831203（AD2/BS 用）だった。
- **FM-11 AD2+ 用**はエミュレータ（Fm11gtk）内蔵の `src/BootRom.h`（WU11-11 V2L2120684）と `src/SubRom.h`（SUB40302841219、$B000-$FFFF の 20,480 バイト）。機種別 ROM 一覧の出典は https://haserin09.la.coocan.jp/fm1116rom.html（ユーザーの指摘）。
- 書き出し先は `sdcard/`（非公開）: BOOT.ROM 4096 B CRC 341674C8、SUBSYSE.ROM 4096 B CRC AC2E9EC0、SUBSYS.ROM 16384 B CRC FD5FAE89。EX 版は `sdcard/_ex_old_20261207/`。
- 影響: ローダ `loader_v0.2.asm` の期待 CRC、`tools/mksd_v0.2.sh`、`rtl/top/test/run_ldr_vl_v0.4.py`、`run_boot_vl_v0.14〜18.sh` を AD2+ 用に変更。EX 用 ROM で通した従来の試験結果（BOOT PASS など）は EX 用ブート ROM の結果であり、AD2+ の実機の結果ではない。

## 2. サブ ROM の起動待ち（SUB-SYSTEM Error #7）
- AD2+ ROM で起動すると、実機・シミュレーションとも画面に `SUB-SYSTEM Error #7 / ADDR= FFAA / Continue ? Then type any key :` が出た。
- 原因: サブ ROM（`$CA21`）は起動時に最大 100 カウント、キューから `0x0050`（キーボード電源投入 OK）を待つ。エミュレータ `SubCpu.cpp` の `SetIoByte(0xAFE0)` は、最初の `$AFE0` 書き込み（NmiMask 中）でキーコード 0x0050 をキューに入れる。RTL に無かった。時間切れで `$9F83` に 0x40 が立ち、ブート ROM（`$52A0`）が状態バイトのビット 6 を #7 と表示した。
- 修正: `fm11_kbd_v0.2.sv`（`inj` 入力、FIFO に 0x0050）、`fm11_sub_v0.8.v`（`kbd_inj`: 最初の `$AFE0` 書き込みでパルス）、`fm11_main_top_v0.18.v`。結果: サブは待機（PC=$CAAB）、メインはメモリチェック（$543x）に進み、実機では `MEMORY CHECK` → `1MB disk Loading` が出た。

## 3. 未解決: IPL のエラー停止
- 実機は `1MB disk Loading` のまま。UART（デバッグ版）でメイン PC が `$057F`〜`$0581`（IPL 内の `BRA *`）に固定。IPL は `JSR $500C/$500F`（ROM のディスク読み込み）が失敗（キャリー、またはエラー番号 10）し、5 回再試行しても失敗すると `$057A` で `$FD03 ← $80` の後に停止する。
- FDC のモデル（`fdc_mb8877`）は `$FD34` bit6 = 密度 0 のとき、エミュレータ同様に size>128 で Record Not Found を返す。ブート ROM が密度を切り替えて再試行するはずで、どのコマンド/応答で失敗するかの調査中（`tb_boot_vl_v0.12.cpp` の IOLOG、または UART の FDC 情報 `dbg_pc_tx_v0.2`）。
- AD2+ ROM で IPL($0400) に着くまでのシミュレーションは約 1.3G クロック（約 50 分）かかる（メモリチェック約 22 秒ぶん）。

## 4. デバッグ UART（実機）
- `dbg_pc_tx_v0.1/v0.2.sv`: 約 0.31 秒ごとに `M<最小>-<最大> S:<最小>-<最大> F:<フラグ>`（v0.2 は `C T R H P N`: FDC の最後のコマンド/トラック/セクタ/$34/ステータス/コマンド回数）を 115200 8N1 で出す。`tn20k_top_v0.5/0.6.sv`、制約 `tn20k_v0.6.cst`（`uart_tx` = ピン 69）。
- 受信: `/dev/ttyUSB1`（番号は環境で変わる。BL616 の UART 側）。2026-12-07 の実測では v0.1 の出力を取得できた。

## 5. 試験結果（2026-12-08、実機なし）
- IO 単体（`run_io_vl_v0.2.sh`）: IO TEST PASS（inj の試験を追加）。トップ結合（`run_io_top_vl_v0.3.sh`）: IO INTEGRATION PASS。
- ローダ経由（`run_ldr_vl_v0.4.py`、TMAX=1 億）: BOOT/SUBSYSE/SUBSYS の CRC OK、SDRAM/BSRAM 差分 0。IPL までは未実施（時間）。
- P&R（top v0.19 + tn20k v0.6）: 論理 12,761（62%）、BSRAM 41/46、違反 0。

## 3.1 IPL エラー停止の原因と対策（2026-12-08 追記）
- 原因: FDC（MB8877 モデル）の `$FD34`（面・密度）/`$FD35`（ドライブ）が読み出せなかった。ブート ROM（`$5B86` 付近）は `$FD34` を読み-変更-書きするため密度ビット(bit6)が 0 に戻り、256B セクタが Record Not Found（status `$10`）になり、IPL が 5 回再試行して `$057F` で停止した。
- 対策: `rtl/fdc/fdc_mb8877_v0.2.v` で `$FD34`/`$FD35` を書いた値のまま読めるようにし、`$FD36` は `$C0 | RDY` とした（エミュレータ MainCpu.cpp に準拠）。
- 検証（シミュレーション、メモリチェックを飛ばす試験専用 ROM）: IPL 以降もセクタ読みが連続し（`off=98304` 以降まで確認）、60M クロック後もメイン CPU は `$804C` 付近で動作、`$057F` には到達しない。
- 試験環境側の修正: `tb_boot_vl_v0.13.cpp` で POST 区間にも SD カード・モデルを動かすようにした（以前は 2 回目以降のブロック読みが必ず err になっていた）。
- 実機は未検証（実機は別件使用中）。新ビットストリームは `build/` に出力予定。

## 3.2 実機確認結果（2026-12-08）
- `build/fm11_tn20k_top0.6dbg_core0.20_20261208.fs` を SRAM に書き込み（`openFPGALoader -m`）。AD2+ ROM + FD0.IMG で IPL を通過し、F-BASIC の画面が出た（確認ヨシ!）。
- キーボード入力は BL616 の UART（FPGA ピン 70 = 受信、69 = デバッグ送信）。Linux では `/dev/ttyUSB1`（SIPEED USB Debugger の if01）、115200 8N1。ここへ `PRINT 123` + CR を送ると画面に出た。Prolific の USB-シリアル（ttyUSB2）は無関係。
- ttyUSB 番号は変わるので `/dev/serial/by-id/` の if01 を使う。
- 未確認: 日本語キー・カナ・特殊キー、FD1/HD、RS232C、長時間動作。

## 3.3 特殊キー入力（2026-12-08）
- `rtl/io/kbd_decode_v0.1.sv`（新規）と `fm11_kbd_v0.3.sv`: ESC シーケンス（xterm: ESC [ A-D/H、n~、ESC O P-S、修飾 1;2/1;5）と生コード `0xFE hi lo`（BREAK = `FE 02 01`）を FM-11 キーコード（エミュレータ KeyCode.h 準拠）へ変換。ESC 単独は 50 ms 待って 0x1B。0x80 以上のバイトは従来どおり捨てる。**カナ入力はエミュレータ側にも無く未対応**。
- デバッグ UART に ` K:hhhh Q:nn B:nn`（最後にサブ/メインへ渡したキーコード、渡した回数、受信バイト数）を追加（dbg_pc_tx v0.3、top v0.20）。
- 送信スクリプト: `tools/sendkey_v0.1.sh <端末> <キー名>`。単体試験 `rtl/io/test/run_dec_vl_v0.1.sh`（DEC PASS）、`run_io_vl_v0.3.sh`（IO TEST PASS）。
- ビットストリーム `build/fm11_tn20k_top0.7dbg_core0.21_20261208.fs`（論理 12,832、BSRAM 41/46、違反 0、Fmax 59.9 MHz）。
- 実機確認（コード到達はデバッグ UART、効果は目視）: 矢印、HOME、INS（挿入 `ABZCDE`）、CLS（PgUp で画面消去）、PF1/PF2/PF5（AUTO/LIST/LLIST）、BREAK（`Break in 10` で Ok に復帰）は確認ヨシ!。ESC 単独、Shift/Ctrl+矢印、EL/DUP/PF 他は、コードの到達のみ確認（効果は未確認）。

## 3.4 HD0 の試験イメージ（2026-12-08）
- `emulator/Fm11gtk/mk09_fm11_hdd.img` と `hdd.img` は中身が空（ほぼ全部ゼロ）で起動できない。シミュレーション（tb_boot_vl v0.14、DIP=$7F、HD0=mk09）では、ブート ROM が MDC で HD を読み（コマンド `$10`/`$22`、`$FDC0-$FDC3`）、`$0400` へ飛ぶが中身がゼロで暴走 → 実機ではメモリチェックに戻る繰り返しになる。MDC の読み出し自体は動作している。
- OS-9 を入れた HD0.IMG をエミュレータ（`fm11 --headless`、`--keys`）で作成: `format /hd0`（Both=y、名前 HD0、verify=n）→ `putldr2 /hd0`（`yy`）→ `build /d0/bl`（`/d0/OS9Boot`）→ `os9gen /hd0 </d0/bl` → `chd /d0; dsave /d0 /hd0 ! shell`。エミュレータで DIP=`$7F`、HD のみで「HARD disk Loading」→「OS-9 Level II Kernel Started !」「System Module Loading Completed !」まで確認（/d0 が無いのでその先は進まない）。
- 作業イメージ: `sdcard/HD0.IMG`（20,643,840 B）。

## 3.5 実機: HD からの起動（2026-12-08）
- SD: HD0.IMG = §3.4 の OS-9 入り HD、FD0 = F-BASIC、FD1 = OS-9、`FM11.CFG` の DIP = `$7F`。ビットストリームは top0.7dbg_core0.21。
- 結果: 「HARD disk Loading」→「OS-9 Level II Kernel Started !」「System Module Loading Completed !」→「Module Loading Error !」。HD の IPL とカーネルの読み込み（MDC + DMAC ch2 + blk_svc + SD）は動作（確認ヨシ!）。末尾のエラーは、カーネルが `/d0`（FD0 = F-BASIC）からモジュールを読もうとして失敗したものと推定（エミュレータでも /d0 が無いとそこで止まる）。FD0 を OS-9 にした確認は未実施。

## 3.6 実機: FD1・HD の確認結果（2026-12-08）
- FD1（OS-9 ディスク）: F-BASIC の `FILES "1:"` が `Bad File Structure`（FDC は正常に読み、F-BASIC 形式でないと判定）。デバッグ UART の最後の FDC ステータスは `P:00`。確認ヨシ!
- FD0 への書き込み: F-BASIC の `SAVE "WTEST"` → `FILES` に表示。SD を PC に戻して `FD0.IMG` に `WTEST` が書かれていることを確認。確認ヨシ!
- HD: FD0 = OS-9（os92hd00.img）、HD0 = §3.4 の OS-9 入り HD、DIP = `$7F`（HD 起動）で、HD から OS-9 が起動し `Time ?` → `dir /hd0 e` で内容を表示 → `copy /hd0/SYS/Errmsg /hd0/ERRCOPY` → `dir`（ERRCOPY, C97）→ `cmp` が `Differences None`。HD の読み書きとも確認ヨシ!（外部動作ヨシ!）
- キー送信: FM-11 側のキー FIFO は 32 個で、満杯だと捨てるため、`sendkey` の `text:` は 1 文字ずつ 0.06 秒間隔にした。
- SD カード: 一度、FAT のブートセクタが 0 になり、カードの再初期化が必要になった（原因未特定。kaizen.txt 参照）。その後の SAVE/copy 試験では再発していない。
- 未確認: RS232C（ループバック無しのため保留）、長時間動作、HD 書き込み後の SD 側 FAT 整合の PC 側確認。

## 3.7 SD の整合確認（2026-12-08、HD 書き込み後）
- カードは PC で正常にマウントでき、FD1/KANJI/BOOT/SUBSYS/SUBSYSE/ANK は元ファイルと一致、FD0（OS-9）は一致。HD0.IMG は元イメージと 31 個の 256 B ブロックだけ異なる（OS-9 のルート・ディレクトリ・ビットマップ・ファイル記述子と、`copy` で増えた Errmsg の複製データ。複製のブロック内容は元の Errmsg と一致）。サイズは同じ 20,643,840 B。HD への書き込みは意図した場所だけに入っている。
- FAT 自体の `fsck.vfat -n` は root 権限が要るため、ユーザーの端末で実行（結果は別途）。

## 3.8 ビープ（I2S）と OS-9 起動の間欠ハング（2026-12-08）
- `rtl/io/beep_i2s_v0.1.sv`（単体試験 PASS: 2 kHz 矩形波、標準 I2S 16 ビット）、`tn20k_top_v0.8.sv`、`tn20k_v0.8.cst`（PA_EN 51、HP_DIN 54、HP_WS 55、HP_BCK 56。Sipeed TangNano-20K-example の audio.cst に準拠）。ビットストリーム `build/fm11_tn20k_top0.8dbg_core0.22_20261208.fs`（論理 12,933、BSRAM 41/46、違反 0、Fmax 61.5 MHz）。**実機の音は未確認**（スピーカー未接続）。
- 新たに見つかった問題: OS-9（HD 起動 + FD0 = OS-9）の起動が間欠的に FDC の最初の読み出し（T1 R1、コマンド `$88`）の後で止まる（5 回中 1 回程度）。kaizen.txt 参照。ビープ回路とは無関係（top0.7 でも発生）。

## 3.9 間欠ハングの根本原因と修正（2026-12-09）

- **原因**: 自作コア mc6809u v0.3 が、CWAI / SYNC で待機中の HALT に応答しない（BA=BS=1 を返さない）。OS-9 のアイドル・ループは CWAI を使う。メイン CPU が CWAI で待っている間は DMAC ch1（FDC）がバスを取れず、FDC の「lost data」タイムアウト（LOST_US=20 ms、S_RDP 経路の `fin(8'h00)`）がデータ無しで読み出しを正常終了させ、「System Module Loading Completed !」の後で止まる。エミュレータでは CPU とバスのタイミングが異なり再現しない。
- **修正**: mc6809u v0.5。`hw_ack = ~halt_l & guard_ok & (u_guard == G_WAIT_CWAI | u_guard == G_WAIT_SYNC)` を S_BX で BS/BA に OR する（`bs <= u_bsba[1] | hw_ack; ba <= u_bsba[0] | hw_ack;`）。
- **シミュレーション**: `rtl/subcpu/test/tb_halt_v0.1.cpp`（v0.3 は CWAI/SYNC が FAIL、v0.5 は HALT PASS）。C モデルとのトレース 3000 サイクル一致、乱数 30 シード一致（`run_random_v0.2.sh` は BA/BS 列を除外）。
- **デバッグ UART v0.4**（top v0.22）: ` f:` = {DMAC ch1 カウント16, 制御8}（最後の FDC コマンド書き込み時）、` d:` = {n_dack16, n_cpu33_8, ctl1_8}、` s:` = ch1 の現在カウント。正常起動は `d:01000084 s:0000`、`N:8F`。
- **実機結果**: top0.11 / core0.25（`build/fm11_tn20k_top0.11dbg_core0.25_20261208.fs`）で SRAM 再書き込みを繰り返し、連続 11 回すべて Time ? まで到達（N:8F、d:…84）。修正前は約 5 回に 1 回止まっていた（偶然通る確率は約 9%）。
- **留意**: 書き込みを繰り返すと BL616 のデバッグ UART（ttyUSB1）が無言になることがあった。USB の抜き差しで復帰。試験は書き込み後 80 秒以上待ってから `N:` を読む（55 秒では起動途中）。
- 確認ヨシ！（実機: 連続 11 回。長時間動作は最後に実施）

## 3.10 ローダ完了後の LED 表示（2026-12-09）

- tn20k_top v0.12 / fm11_main_top v0.23（`act[1:0]`）。ローダ中は従来表示（下位 2 ビットに状態コード）。完了後は LED5=FDC、LED4=HDD、LED3=サブ CPU（PC 変化）、LED2=メイン CPU（PC 変化）、LED1=SDRAM 準備完了、LED0=ハートビート（約 1.2 秒周期）。
- FDC はコマンド等の書き込み・データ読み出し・ch1 DMA、HDD は `$FDC0-$FDC3` と ch2 DMA で点灯。約 40 ms の引き延ばしでアクセスランプ風にし、ステータス ポーリングは除外。CPU の LED は PC が約 40 ms 以上止まる（長い HALT、CWAI アイドル）と消灯。
- 未実装命令の警告 LED は廃止（デバッグ UART の `F:` に残る）。
- 実機確認: ユーザーが点灯を確認（`build/fm11_tn20k_top0.12led2_core0.25_20261209.fs`。Fmax 64.2 MHz）。

## 3.11 画面読み取り（テキスト VRAM ダンプ）（2026-12-09）

- 目的: 実機の画面を、ユーザーに見てもらわずシリアルで読む。
- 使い方: キーボード UART（BL616、115200 8N1、`/dev/ttyUSB1`）に **0xFD を 1 バイト送る**と、デバッグ UART に `[SCR]` 〜 `[/SCR]` の間にテキスト画面（CRTC R1/R6/R12/R13 から桁数・行数・開始アドレスを求める。0x20-0x7E 以外は `.`）が出る。0xFD はキー入力には渡らない（fm11_kbd v0.4）。読み出しスクリプトの例は作業用 `scr.py`（未登録）。
- 実装: fm11_sub v0.9（キャラクタ VRAM コードの第 3 読み出しポート）、fm11_kbd v0.4、dbg_pc_tx v0.5（ダンプ FSM）、fm11_main_top v0.24、tn20k_top v0.13。Logic 13,682、BSRAM 42/46、Fmax 59.9 MHz。試験: `rtl/io/test/tb_scr_v0.1.cpp`・`run_scr_vl_v0.1.sh`（DUMP PASS）。
- 制約: グラフィックは読めない。漢字・カナは `.`。コード 0x00（空き）も `.` になる（次版で空白にする）。
- 実機で確認: F-BASIC の起動メッセージ、FILES の一覧、エラー文が読めた。
- 発見: DEMO は 5340 行 `SCREEN1,0,0` で Illegal Function Call。`SCREEN 1` だけを実行しても同じエラーで、`SCREEN 0` と `SCREEN 2` は通る（`SCREEN ,1,,7,7` も通る）。SCREEN 1 に必要なハードウェア応答が足りない可能性（調査中）。

## 3.12 400 ライン表示とグラフィック二重像の修正（2026-12-09）

- **SCREEN 1**: 400 ライン表示（`FM11.CFG` の `MODE=1`）でのみ有効。`MODE=0` では `Illegal Function Call`（エミュレータも `--modesw 0xF4` で同じ）。DEMO は `MODE=1` が必要。
- **現象**: 400 ラインで DEMO を動かすと、グラフィック・漢字・ロゴが横に約 8 ドットずれて二重に見えた（B・R・G の一部のプレーン）。CPU から読んだ VRAM（POINT）は正しく、行バッファ gbuf に隣のワードの複製があった。
- **調査手段**: fm11_video v0.3 の `gd_a/gd_q` と、キーボード UART に 0xFC を送ると行バッファを `[GB]`〜`[/GB]` で 16 進ダンプする機能（fm11_kbd v0.5、dbg_pc_tx v0.6、top v0.25）。縦線 8 本のパターンで gbuf の不一致エントリ数を数えた（run 手順は作業用 `gbcheck.py`）。
- **原因**: SDRAM クロック位相 `PSDA_SEL="1000"` では、8 ワード連続読み（映像）で一部ビットが隣のワードを取り込む。単発読みはバスに前の値が残るので気付かなかった。
- **位相の実測**（不一致 / 160）: 0000 = 160、0001 ≈ 90、1000 = 20、**1001〜1111 = 0**。中央の `1100` を採用（tn20k_top v0.15）。
- **実機結果**: DEMO の画面（グラフィック）が二重像なしで表示された（ユーザーの写真で確認）。ビットストリーム `build/fm11_tn20k_top0.15psda_core0.25_20261209.fs`（Logic 13,707、BSRAM 43/46）。
- **注意**: 位相の良好範囲は基板・温度で変わりうる。長時間試験で再確認する。

## 3.13 DEMO 停止と SDRAM 位相の調査（中断中、2026-12-09）

- **DEMO の停止**: 位相 1001 / 1100 では、DEMO が起動後 60 秒ほどでメイン PC `$F4FB-$F504` のループに入って進まない（BREAK・キーとも効かない）。実機で BASIC の PEEK で見たコードは「LDA #$80; STA <$05 …; LDA <$05; BPL（bit7 待ち）」で、直接ページ `$05` の bit7 を割り込み処理が立てるのを待つ形。位相 1000 の DEMO は途中の画面（請求書、エディタ、ロゴ）まで進んだが、最後まで走らせてはいない。
- **位相 1010**: 画面が絵にならない（CPU の単発読みが不安定）。位相 1100 でも起動が `$5059-$505E`（`LDA $FD05; BMI`、サブの busy 待ち）で止まることがあった。位相 1000 の v0.16（割り込みカウンタ入り）でも同じ停止が出たので、起動停止は位相だけが原因とは限らない。**起動の停止率は未計測**。
- **仮説**: 映像のバースト読み（連続 READ）と CPU の単発読みで、SDRAM 読み取りの良好な位相範囲が違う。バーストだけ別の取り込みにする案、または映像取得を単発読みにする案。
- **追加した調査機能**（コードのみ）: top v0.26 / dbg_pc_tx v0.7 / tn20k_top v0.16。`i:` = {$FD03、$FD02、IRQ 回数、FIRQ 回数、IRQ ベクタ読み、FIRQ ベクタ読み}。ビットストリーム `build/fm11_tn20k_top0.16int_core0.25_20261209.fs`（Logic 13,815、BSRAM 43/46）。止まった割り込みの特定は未実施（起動停止を先に再現・切り分ける必要がある）。
- **次にやること**: (1) 起動停止率を、位相 1000/1100 と 0.15/0.16 で各 5 回以上測る。(2) 位相 1000 で DEMO を最後まで走らせ、$F4FB で止まるかを見る。(3) 止まった時の `i:` を読む。(4) バースト読みの取り込み方法を決める。
- **ボードの状態**: SRAM に top0.16 系（位相 1000 か 1100 のいずれか、最後の試験の途中）が載っている。フラッシュは top0.12led2（デバッグ UART あり、位相 1000、LED 動作表示版）のまま。SD カードは FD0=F-BASIC、`DIP=$BF`、`MODE=1`。

## 3.14 IOB 取り込み・動的位相・リセット不具合（2026-12-09）

- **IOB 取り込み**（sdram_ctrl v0.5）: DQ 入力を常時取り込みのレジスタ `dq_q`（`syn_useioff`）で受ける。P&R ごとに取り込み時刻が変わらないようにするため。I/O レジスタ数が 57 → 89 になり、DQ 32 本が IOB に入ったことを確認。RD_SMP の既定は CL+2。シミュレーション（run_sdram_vl_v0.5.sh）は PASS。
- **警告の解消**: top v0.27（キーボード信号の宣言を前へ）、sub v0.10（`r_e0…r_f4` の宣言を前へ）。EX3638（暗黙宣言）が出なくなった。
- **動的位相**（tn20k_top v0.18）: rPLL を `DYN_DA_EN="true"` にし、キーボード UART に 0xE0〜0xEF を送ると PSDA を下位 4 ビットに変えて約 39 ms のソフトリセットを行う。0xFB はリセットだけ。JTAG 書き込みなしで位相を試せる（JTAG 書き込みの後に BL616 の UART が無言になることがあるため。復旧は USB の抜き差しだけ）。
- **リセット不具合**: F-BASIC を動かした後にリセット（0xFB/0xEx、S1 も同じ経路）すると、ローダが完了せず（F:10）メイン PC が $0000-$FFFF を走る。原因は、mc6809u が ce の来たときだけ reset_n を取り込むのに、外部リセット rst_n の間は ce = 0 だったこと。CPU はリセットされず、前のレジスタのままローダのメモリ・マップで走っていた。電源投入時は初期値がリセット状態なので気付かなかった。
- **修正**: fm11_main_top v0.28。rst_n の間 `crst = 300` にして、解除後にローダ完了時と同じ再リセット（ce を間隔を空けて与える）を行う。実機で F-BASIC 実行後の 0xFB リセットから F-BASIC まで再起動することを確認。当時のビットストリーム（sdram_ctrl v0.5、Logic 14,093、Fmax 63.7 MHz）は sd06 版に置き換えたため削除。
- **P&R 依存の不安定**: v0.15（位相 1100）は F-BASIC の起動・PRINT とも正常だが、観測用カウンタを足しただけの v0.16 は起動途中でサブが暴走した。v0.18 + v0.28 は手で確かめた位相 7（sdram_ctrl v0.5）と位相 C（v0.4 に戻した版）で、F-BASIC の 2 問目以降に応答しなかった。DQ の出力イネーブルは 1 本のレジスタから 32 本の I/O へ配線され、IOB に入らない（ビットごとに 32 個のレジスタにしても IOB には入らなかった。I/O レジスタ数は 88 のまま）。このため書き込み時の駆動開始が P&R ごとに変わる、と推定した。
- **対策**: sdram_ctrl v0.6。書き込みデータと OE を WR の 1 クロック前（tRCD 待ち）から出し、WR の後も 1 クロック保つ。OE の配線遅延が 1 クロック未満なら影響しない。SDRAM 試験（run_sdram_vl_v0.6.sh）は PASS。
- **位相スイープ**（v0.18 + main v0.28 + sdram_ctrl v0.6、`build/fm11_tn20k_top0.18dyn_core0.28_sd06_20261209.fs`、Logic 13,830、Fmax 60.1 MHz）。測り方: 0xEx でリセットし 80 秒後の起動状態、F-BASIC の質問に CR を 6 秒間隔で 3 回、`PRINT 123*3` → 369、縦線 8 本の行バッファ不一致数 / 160。

| 位相 | 起動 | 文字 | 行バッファ不一致 |
|---|---|---|---|
| 0, 8, 9 | 停止（$5059 または サブ暴走） | — | — |
| 1〜7 | 可 | 可 | 28 |
| A | 可 | 可 | 16 |
| **B〜F** | 可 | 可 | **0** |

- **採用候補**: 良好範囲 B〜F の中央の **D（292.5 度）**。起動率と DEMO を確認中。
- **試験手順の注意**: CR を 3 秒間隔で送ると F-BASIC の質問に答え損ね、全位相で「文字の応答なし」と誤判定した（初回スイープ）。間隔 6 秒で正しく判定できた。
- **位相 D の結果**: 0xED リセットからの起動 5 回中 5 回とも、起動・PRINT・行バッファ不一致 0。確認ヨシ。続けて `RUN "DEMO"` を約 14 分走らせ、停止しなかった（メイン PC・サブ PC の範囲が変わり続け、FDC コマンド回数と IRQ 回数が増え続けた。$FD02 は $04 と $14 を行き来）。以前の「約 60 秒で $F4FB に入って止まる」は再現しなかった。画面（HDMI）の目視は未確認。
- **残り**: (1) HDMI の DEMO 画面の目視確認（ユーザー）。(2) 静的既定値を D にしたビットストリーム（電源投入時は 0xEx を送らずに位相 D）の作成とフラッシュ書き込み（ユーザーの指示待ち）。(3) 長時間試験で位相 D の余裕を再確認。

## 4. その後の経過（2026-12-11〜12-13、v0.2 で追記）
詳細は各文書。ここは時系列の索引。

| 日付 | 内容 | 結果・文書 |
|---|---|---|
| 12-11 | 配置配線しだいで sub が暴走する不具合の原因は BSRAM の同番地同時読み書き。分散 RAM 化で修正 | 修正版は 6/6 成功、修正前は 3/3 失敗。`FM11AD2P_bsram_collision_postmortem_v0.3.md`、`FM11AD2P_sdram_timing_verify_v0.2.md` |
| 12-11〜12 | sub バス追跡回路 → 二重読み照合 → 追跡を外した v0.14。DEMO の暴走は配置に敏感で、原因は特定できていない | `FM11AD2P_subtrace_design_v0.1.md`、`FM11AD2P_doubleread_design_v0.3.md`。フラッシュは sub v0.14、配置 1 |
| 12-12 | Z80 ボード（Matenro 方式、案 Z2）S1〜S4。実機で `Z80 1  66  66  13`。400 ライン 2 画面（video v0.5） | `FM11AD2P_z80bd_*`、資源は `FM11AD2P_fpga_resource_v0.3.md` |
| 12-12 | 6809 側ソフト（OS-9 L2）: xlink、xrun、cpm（CP/M-80）、etime、Dhrystone を実機で確認。Turbo Pascal も動作 | `FM11AD2P_z80bd_sw6809_design_v0.2.md`、ソースコード台帳 R44〜R49 |
| 12-13 | F-BASIC DEMO「売上伝票」の日付に `(財)` が出た。原因は SD の KANJI.IMG の第一水準が FM-11 の ROM でなかったこと（RTL の不具合ではない）。第一水準はエミュレータの KanRom.h（FM-11 の ROM）から作り直した | `FM11AD2P_rom_image_guide_v0.3.md` §3。実機とエミュレータで表示が違うときは、まず SD の ROM イメージを比べる |
| 12-13 | **`FDC_FAST=1`**（tn20k_top v0.22）。FDC の待ち時間（ステップ、ヘッドロード、回転待ち、バイト間隔）をなくした。実機で FD の読み込みが速くなり、DEMO が 2〜3 周、エラーなし | ソースコード台帳 R50。**v0.21 までは `FDC_FAST=0`（実機相当の待ち）だった**。CFG からは変えられない（`FM11AD2P_loader_design_v0.4.md` §15） |
| 12-13 | RS232C ch0（ピン 27/28 を短絡）のループバック: F-BASIC から A3 を送り、A3 を受信。RxRDY のビットが F-BASIC の側で先に読まれて 0 に見えることがある（データで判定する） | ソースコード台帳 V43・V45。Verilator の試験あり |
| 12-13 | デバッグ UART が出たり出なかったりする。USB の抜き挿しのタイミングで変わる。`FDC_FAST` とは無関係。**BL616 側が止まるという見立て（未検証）** | `kaizen.txt`（git 管理外）。検証: ロガーを先に起動してから USB を挿す／挿して 30 秒以上待ってから開く |
| 12-14 | 割り込み全修正版（FDC INTRQ・PTM フラグ・サブのキャンセル/アテンション/Break。`FM11AD2P_irq_audit_v0.3.md`）を SRAM に書き込み、HDMI で起動を確認。デバッグ UART は書き込み直後のバックログ 60 行のあと沈黙（12-13 と同じ BL616 側の症状） | `build/fm11_tn20k_top0.24_core0.35_loader0.4_video0.5_z80bd0.3_fdc0.6_ptm0.3_sub0.15_fdcfast_cfg_sdc0.21_place1_20261214.fs` |
| 12-15 | メイン・バス FSM 修正版（main_top v0.36、ソースコード台帳 R58・R59）を SRAM に書き込み、HDMI で起動を確認（**外部動作ヨシ**）。デバッグ UART は無言。測定（v0.35 → v0.36）: cpubusy 手元 14 s → **9 s**（F$Time 9。シム 8.89 s と一致）、race 6809 46.823 → **29.034 s**（エミュレータの目安 27.06 s より 7% 長い。残りの内訳は `FM11AD2P_memcycle_shorten_study_v0.1.md`）、race Z80 88.001 → 91.490 s、duo -1 10.928 → **6.455 s**、duo -z 20.538 → 20.893 s、duo 両方 7.762 → 5.325 s（6809 17 → 19 行、Z80 8 → 6 行）、Dhrystone 120 → **193 回/s**。6809 側は約 1.6 倍。Z80 側が 2〜4% 遅くなったのは、メインの SDRAM 要求が増えて Z80 の待ちが延びたためと見ている（未検証） |
| 12-15 | メモリー・サイクル短縮版（main_top v0.37 + sdram_ports v0.6、案 A・B・C。ソースコード台帳 R60・R61）を SRAM に書き込み、HDMI で起動を確認（**外部動作ヨシ**）。測定（v0.36 → v0.37）: cpubusy 9 → 9 s（F$Time 9、秒単位のため差は見えない）、race 6809 29.034 → **26.939 s**（−7.2%。エミュレータの目安 27.06 s とほぼ同じ）、race Z80 91.490 → 93.115 s、duo -1 6.455 → **6.062 s**、duo -z 20.893 → 21.061 s、duo 両方 5.325 → 4.989 s（6809 20 行、Z80 5 行）、Dhrystone 193 → **203 回/s**。Z80 側は v0.35 から計 5.8% 遅くなった（SDRAM の優先順位がメインより低く、メインの要求が増えた分だけ待つと見ている。未検証）。同日、v0.37 をフラッシュに書き込み、電源の入れ直しで起動を確認 |

- 2026-12-13 時点の現行ビットストリーム: `build/fm11_tn20k_top0.22_core0.33_video0.5_z80bd0.3_fdcfast1_sdc0.21_place1_20261213.fs`（Logic 約 80%、CLS 91%、BSRAM 39/46、sys54 Fmax 63.8 MHz、違反 0）。
- 未確認（v0.1 から変わらず）: カナ入力、FD1/HD、RS232C の外部機器との通信、長時間動作、サウンドの実機確認。
