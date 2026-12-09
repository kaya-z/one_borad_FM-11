<!-- FM11AD2P_prehw_check_v0.1.md  版: 0.1  作成: 2026-12-07  状態: 実機前確認（matenro 実績との差分表）-->
# 実機前確認 v0.1（SDRAM クロック位相・HDMI・ピン）

目的: 実機試験の直前に、実機実績のある matenro（/export/nas/archives/matenro/fpga/tn20k）との**条件の差**を洗い出し、差があるものを実機試験時の確認項目にする。KY（2026-12-07）: 実績の丸ごと流用で条件差を見落とす危険 → 差分表で防止。

## 1. 差分表
| 項目 | matenro（実機実績） | 本設計（tn20k v0.4/v0.5） | 判定 |
|---|---|---|---|
| システム・クロック | 67.5 MHz（27×5/2、既定）。54 MHz 設定も sdram 設計書にあり（IDIV 0、FBDIV 1、ODIV 16） | 54 MHz（IDIV 0、FBDIV 1、ODIV 16、VCO 864 MHz） | matenro の 54 MHz 設定と同一。周期が長く 67.5 MHz より楽 |
| SDRAM クロック | CLKOUTP、PSDA_SEL "1000"（180 度） | 同じ（`SDRAM_PSDA = "1000"`） | 同一 |
| SDRAM 読み取り | データを READ 登録の 3 クロック後に取り込み、BL=1 | `RD_SMP = CL + 1`（3 クロック）、BL=1 で 8 連続 READ（A10 は最後） | 同一方針（BL≥4 は実機で失敗の記録あり → BL=1） |
| SDRAM ポート名 | `O_sdram_*`、`IO_sdram_dq`（ピン制約なし） | 同名・制約なし | 同一 |
| HDMI PLL | IDIV 2、FBDIV 13、ODIV 4 → 126 MHz（5 倍クロック）、CLKDIV 5 → 25.2 MHz | 同一 | 同一 |
| HDMI ピン・IO タイプ | hdmi.cst / tn20k.cst | `tmds*`、`hdmi_hpd` の行を diff して**完全一致** | 同一 |
| TMDS シリアライザ | OSER10 + TLVDS_OBUF、クロックは pclk を TLVDS_OBUF | 同一構成 | 同一 |
| タイミング制約 | clk81 / clk81p（位相 180）の生成クロックを定義 | v0.5 で `sdclk54`（位相 180）を追加。STA 上は SDRAM 出力に経路がなく「no timing paths」（matenro も I/O 遅延は未定義） | SDRAM の I/O タイミングは STA で検証されない。実機での確認項目 |
| モニタ解像度 | 640×480@60（pclk 25.2 MHz。実際は 25.175 MHz 規格に対し +0.1%） | 同 | モニタが受けるかは実機確認 |

## 2. ピン（実機未確認の一覧）
| 信号 | ピン | 出所 | 実機確認 |
|---|---|---|---|
| sys_clk | 4 | Sipeed 例 / matenro | matenro で実績 |
| s1 / s2 | 88 / 87 | 同上 | 同上 |
| led[5:0] | 15-20 | 同上 | 同上 |
| SD カード | 83 / 82 / 84 / 81 | nestang / matenro | 同上 |
| HDMI | 33-40（クロック 33/34、データ 35/36、37/38、39/40）、HPD 26 | matenro | 同上 |
| uart_rx（キーボード、BL616） | 70 | matenro / Sipeed | 同上（matenro の uart_rx と同じピン） |
| rs_tx / rs_rx | 27 / 28 | Sipeed rgb_lcd 例の LCD_B（LCD コネクタ）から採った空き端子 | **未確認**。実機で外部ドライバ/ループバックを確認 |

## 3. 実機試験で最初に確認する項目（優先順）
1. LED（ローダ状態）が動く: クロック・リセット・PLL ロック。
2. SDRAM: 自己診断（ローダが SDRAM に ROM を書いて CRC を確認）。失敗したら `SDRAM_PSDA` を変える（"0100"/"1100" 等。matenro の知見）。
3. SD カード（ローダの SD CARD OK / FAT32 OK）。
4. HDMI: 画像が出るか。出なければ HPD、モニタの対応（640×480@60）、クロック極性。
5. キーボード（BL616 UART 115200）、RS232C ループバック（27 ↔ 28 を短絡して送受信）。

## 4. 結論
クロック・PLL・HDMI・SDRAM の設定は matenro の実績設定と同一かそれと等価で、**机上で確認できる範囲の差は見つからなかった**。残る差は 54 MHz 駆動（matenro は 67.5 MHz が既定）と、SDRAM I/O タイミングが STA 対象外である点で、いずれも実機で確認するしかない。
