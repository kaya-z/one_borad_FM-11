<!-- FM11AD2P_hw_test_procedure_v0.1.md  版: 0.1  作成: 2026-12-07  状態: 実機試験手順書（実機は未試験）-->
<!-- 2026-12-08: ROM の CRC を AD2+ 用に更新（docs/FM11AD2P_bringup_notes_v0.2.md §1 参照） -->
# 実機試験手順書 v0.1（Tang Nano 20K、ワンボード FM-11 AD2+）

前提: シミュレーション（Verilator）での検証は完了（ソースコード台帳 V20〜V24）。実機でしか確認できない項目の確認順は [実機前確認 v0.1](FM11AD2P_prehw_check_v0.1.md) §3。**実機で確認するまでコミットしない**（ユーザー方針）。接続できたら「接続ヨシ!」、外部機器との動作が確認できたら「外部動作ヨシ!」と喚呼する。

## 1. 用意するもの
| 項目 | 場所/内容 |
|---|---|
| ビット・ストリーム | `build/fm11_tn20k_top0.4_core0.16_20261207.fs`（SRAM/フラッシュ共通の Gowin 形式）、同 `.bin`（参考。使わない見込み）。論理 11,904、BSRAM 41/46、sys54 Fmax 60.531 MHz。SHA-256（.fs）= cdf9b67b…89d8bf2、（.bin）= be13cbb9…c9447。P&R レポート: 同名 `.rpt.txt` |
| SD カード | SDHC/SDXC（SDSC は不可）、FAT32、**空に初期化**。内容は `sdcard/`（BOOT.ROM、SUBSYSE.ROM、SUBSYS.ROM、KANJI.IMG、ANK.ROM、FD0.IMG、FM11.CFG）。`sdcard/` は実機 ROM を含むので**公開しない** |
| SD 書き込み | `tools/mksd_v0.1.sh <カードのマウント・ポイント>`（vfat・空・ROM の CRC を確認してから書く。デバイス・ファイルには書かない） |
| 書き込みツール | `openFPGALoader` v0.10.0（手元の版。`-b` なしで書く。§6）。ケーブルの BL616 は USB（キーボードにも使う UART と同じ USB-C） |
| HDMI モニタ | 640×480@60 を受けるもの（pclk 25.2 MHz） |
| キーボード | ホストの端末ソフトから BL616 の USB シリアル（115200 8N1）へ送る。raw モード、ソフトウェア・フロー制御は切る |
| RS232C | TX = 27、RX = 28（3.3 V TTL。Sipeed 例からの流用。**2026-12-13 に、27 と 28 を短絡したループバックで、F-BASIC から送った値（A3）がそのまま受信できた**）。ループバックは 27 と 28 を短絡。**F-BASIC から状態（$FD07）を PEEK するときは、先に `POKE &HFD02,0`（IRQ マスクを全部オフ）。しないと F-BASIC の割り込みが先に $FD06 を読み、RxRDY が落ちて ST=85 に見える（2026-12-13、実機で ST=87 / D=A3 を確認）** |

## 2. SD カードの作り方
1. カードを FAT32 で初期化（空にする）。例（デバイス名は必ず自分で確認）: `sudo mkfs.vfat -F 32 /dev/sdX1`。**デバイス名を間違えるとデータが消える**。ここは手作業で。
2. マウントして `tools/mksd_v0.1.sh /mnt/…`。「OK」が 7 行出ること。
3. アンマウントしてから抜く。

FM11.CFG（任意。無ければ既定 DIP = `$BF`、MODE = 0）: `DIP=$BF`（ブート順/ドライブ）、`MODE=0`（200 ライン。1 = 400 ライン）。

## 3. 試験手順
**KY（試験前の危険予知）**: ① SD カードの誤フォーマット（デバイス名の取り違え）、② HDMI/SD の抜き差し中の通電、③ 書き込み先を SRAM とフラッシュで取り違える（まず SRAM で試す）。

| 段階 | 操作 | 期待 | 失敗時 |
|---|---|---|---|
| 0 | 本体を USB で接続（**接続ヨシ!**）。`openFPGALoader -m <.fs>`（SRAM）で書く | 書き込み成功 | `lsusb`/`dmesg` で認識を確認。フラッシュ（`-f`）には書かない |
| 1 | LED を見る（負論理で点灯 = 1）: LED0 = PLL1 ロック、LED1 = PLL2 ロック、LED2 = SDRAM 初期化済み、LED3 = ローダ完了、LED4/5 = ローダ状態コードの下位 2 ビット（完了後は cpu_unimpl / sub_unimpl） | LED0,1,2 が点灯 | LED0/1 無し: クロック。LED2 無し: SDRAM（`SDRAM_PSDA` を `0100`/`1100` へ変えて再合成） |
| 2 | SD カードを挿して S1（リセット）を押す。HDMI にローダ画面 | `FM-11 LOADER v0.1` / `SD CARD OK` / `FAT32 OK` / 各 ROM の CRC が OK（BOOT 341674C8（AD2+。EX 用は 447CAA6F）、SUBSYSE AC2E9EC0（AD2+）、SUBSYS FD5FAE89（AD2+））/ `FD0.IMG EXTENTS 01 TYPE 01` | 画面が出ない: HDMI（HPD、モニタ対応）。SD 異常: LED の状態コード 02 |
| 3 | 約 4〜10 秒（FDC_FAST=0 の版では、FD 読み込みはシミュレーションより遅い。2026-12-13 以降の版（トップ v0.22）は FDC_FAST=1 で速い）待つ | FM-11 のブート画面（IPL が走る）。LED3 点灯 | 画面が止まる: 状態コードと cpu_unimpl/sub_unimpl LED |
| 4 | キー入力（BL616 USB シリアルから） | 文字が表示される | 70 ピン、ボーレート |
| 5 | RS232C: 27-28 を短絡、ソフトから COM0 へ送受信 | ループバックで受信 | ピン 27/28 |
| 6 | 外部機器（端末）と RS232C | **外部動作ヨシ!** | |

## 4. 記録すること
各段階の結果と日時、LED の状態、画面の写真、使ったビット・ストリームの SHA-256。不具合が出たら `kaizen.txt` に原因と再発防止策を書く。

## 5. 既知の未確認・リスク
- 54 MHz 駆動の SDRAM（matenro は 67.5 MHz が既定）。STA の対象外（出力のみ）。
- RS232C のピン 27/28（Sipeed の LCD コネクタ端子）。
- 8251 の受信条件（RTS と DTR。実機の 8251 は RxEN）。
- CFG の BAUD/DEL/BREAK/PACE は未反映（固定値: キーボード 115200、RS232C 9600、DEL = BS、BREAK なし）。
- 書き込みツール（上記）。

## 6. 書き込みツール（訂正 2026-12-07）
**更新は不要**。手元の openFPGALoader v0.10.0 は `-b tangnano20k` が一覧に無いが、**`-b` を付けなければボードを自動検出して書ける**。matenro システムが同じ Tang Nano 20K・同じ v0.10.0 で SRAM もフラッシュも書いて実機動作を確認済み（出典: `<matenro>/docs/MANUAL.md` §4.3「`-b` なし: 0.10.0 で確認」、`TN20K.md` §8、2026-11-15 SRAM、2026-11-19 フラッシュ）。
（前版の §6 は Web の一般情報だけを調べて「ソースからビルドが必要」とした誤り。同じユーザーの実績資料を先に見るべきだった。kaizen.txt に記録。）

```bash
openFPGALoader -m build/fm11_tn20k_top0.4_core0.16_20261207.fs    # SRAM（電源を切ると消える。まずこちら）
openFPGALoader -f build/fm11_tn20k_top0.4_core0.16_20261207.fs    # フラッシュ（試験が通ってから）
```
- `-f` は書いている間も終わっても何も表示せず、終了コード 0 で終わる（異常ではない）。書き込み直後の UART に数文字の文字化けが出ることがあるが、書き込みの雑音で故障ではない（matenro の記録）。
- ファイルは `.fs`（SRAM / フラッシュ共通）。
- BL616 の USB は 2 つのシリアルに見える。Linux では **`/dev/ttyUSB1` が JTAG、`/dev/ttyUSB2` が UART（FPGA のピン 69 = TX、70 = RX）**（番号は環境で変わる。`dmesg` で確認）。キーボード入力は `picocom -b 115200 /dev/ttyUSB2` 等で送る（端末側はフロー制御なし）。
- udev・グループ: `dialout` に所属済み。`openFPGALoader` で権限エラーが出たときだけ udev を設定する。
- JTAG が検出できなくなった場合: P&R で `use_sspi/ready/done/mspi_as_gpio = 1` を指定しているのは matenro と同様の想定（SD 端子 81-84 が SSPI 兼用）。`use_jtag_as_gpio` は指定していない。検出できないときは、これらのオプションを外して再ビルドして切り分ける。
