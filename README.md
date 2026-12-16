# one_borad_FM-11 — 第三の FM-11

> **実機でもない。シミュレータでもない。**
> 富士通 FM-11 AD2+ を、FPGA 1 枚（Tang Nano 20K）の中で **ハードウェアとして再構成** する、第三の勢力。

FM-11 AD2+ のメイン CPU 基板、サブ CPU（表示）基板、FDC/DMAC、HDD コントローラ、キーボード、RS232C、漢字 ROM、HDMI 出力までを 1 枚の FPGA に押し込み、F-BASIC と OS-9 を動かすプロジェクトです。

- 本物の FM-11 本体がなくても動きます。必要なのは FPGA ボード 1 枚と microSD カード、HDMI モニタだけです。
- ソフトウェアのエミュレータのように PC の上では動きません。**FM-11 の回路を FPGA の中のロジックとして組み、HDMI の信号も FPGA から直接出します。**（システムクロックは 54 MHz で、MC6809 コアの動作周波数ではありません）
- CPU（MC6809）も自作です。マイクロコード方式の `mc6809u` をメイン用・サブ用に 2 個載せています。

```
          実機（FM-11）            エミュレータ            ★ このプロジェクト
  何で動く  本物の FM-11          PC のソフトウェア        FPGA の中のロジック
  CPU       MC6809 チップ           ソフトウェア             自作 mc6809u（RTL）
  ディスク  フロッピー              イメージ・ファイル       microSD の FD/HD イメージ
  表示      専用モニタ              PC のウィンドウ          HDMI 640×480
  入力      専用キーボード          PC のキーボード          USB シリアル（ターミナルから）
```

## できること（実機で確認済み）

- AD2+ のブート ROM、サブシステム ROM でブートし、F-BASIC が起動する。
- 日本語表示（漢字 ROM をカードから SDRAM に読み込む）、グラフィック。
- キー入力: USB シリアルからの文字、矢印、HOME、INS、CLS、PF キー、BREAK（ESC シーケンス / 生コード）。
- OS-9 の起動。
- 1 MB の主記憶（SDRAM）、2HD ディスク・イメージ（SD カード上のファイル）。FD の読み込みは、実機のフロッピー相当の待ち時間をなくした（`FDC_FAST=1`）ので速い。
- 400 ライン 2 画面の表示（video v0.5。DEMO の 1 画面目を実機で確認）。
- **Z80 ボード**（Matenro の Z80 を載せた拡張ボード。Z80 の 64KB は 6809 から独立で、窓とメールボックスで触る）。OS-9 のドライバ `xlink`、実行コマンド `xrun`、**CP/M-80 を実行する `cpm`**（Turbo Pascal、Dhrystone も実機で確認）。設計は [docs/FM11AD2P_z80bd_s1_design_v0.1.md](docs/FM11AD2P_z80bd_s1_design_v0.1.md)、[docs/FM11AD2P_z80bd_sw6809_design_v0.4.md](docs/FM11AD2P_z80bd_sw6809_design_v0.4.md)。
- **CP/M のディスク・イメージ**: FM-11 の CP/M 2D イメージ（327,680 B）を FD1 の OS-9 ファイルとして置き、`cpm -i=B:/d1/X.IMG`（読み出し）、`cpm -w -i=B:/d1/X.IMG`（書き込み）で B: などのドライブにできる。PIP で OS-9 と CP/M のイメージの間を複写でき、実機で全バイト一致を確認（設計: [docs/FM11AD2P_cpm_fd1_image_study_v0.3.md](docs/FM11AD2P_cpm_fd1_image_study_v0.3.md)）。`os9/mkstd_os9_v0.1.sh` で、測定ツール（etime・cpubusy・race・duo・dhry ほか）入りの OS-9 標準ディスクを作れる。
- **速度**（実機、v0.37）: 6809 はメイン・バス FSM の修正（v0.36）とメモリー・サイクル短縮（v0.37）で、OS-9 の Dhrystone 203 回/s、race 6809 26.9 s（v0.35 の 46.8 s から約 1.7 倍）。Z80 側は v0.35 から約 6% 遅い（SDRAM の優先順位による。[docs/FM11AD2P_z80_slowdown_study_v0.2.md](docs/FM11AD2P_z80_slowdown_study_v0.2.md)）。
- RS232C ch0（ピン 27/28）: ループバックと外部機器との通信。
- 2HD ディスク FD1、HD（SD カード上のイメージ）。

未確認: カナ入力、長時間動作、サウンドの実機確認。詳細は [docs/FM11AD2P_bringup_notes_v0.2.md](docs/FM11AD2P_bringup_notes_v0.2.md)。

## 必要なもの

| 項目 | 内容 |
|---|---|
| FPGA ボード | Sipeed **Tang Nano 20K**（GW2AR-18C、内蔵 SDRAM 64 Mbit） |
| microSD | SDHC/SDXC、FAT32（空に初期化して使う） |
| モニタ | HDMI（640×480@60） |
| PC | ビットストリーム書き込み（`openFPGALoader`）とキー入力（シリアル端末、115200 8N1） |
| **ROM とディスク・イメージ** | **このリポジトリには含まれません**（下記「ROM について」） |

## ROM について（重要）

FM-11 の ROM・ディスク・イメージは著作物のため、**このリポジトリには入れていません**。`.gitignore` で除外しています。ご自身で適法に入手したものを SD カードに置いてください。

| SD カードのファイル | 内容 |
|---|---|
| `BOOT.ROM` | AD2+ のブート ROM（4 KB） |
| `SUBSYSE.ROM` / `SUBSYS.ROM` | サブシステム ROM（4 KB / 16 KB） |
| `ANK.ROM` | ANK フォント |
| `KANJI.IMG` | 漢字イメージ 256 KB。東雲 16 ドットフォントから生成できる（`tools/mkkanji_v0.1.py`、`third_party/shinonome`）ので、実機の漢字 ROM は不要 |
| `FD0.IMG` | 2HD ディスク・イメージ（標準 1,021,696 B） |
| `FM11.CFG` | 任意。DIP スイッチ相当（`DIP`）、200/400 ライン（`MODE`）。効くキーはこの 2 つだけ |

ROM とイメージの作り方・ファイル形式は [docs/FM11AD2P_rom_image_guide_v0.3.md](docs/FM11AD2P_rom_image_guide_v0.3.md) にまとめています。

**SD カードのフラグメンテーション**: イメージ・ファイルが SD カード上で断片化している（複数の領域に分かれている）と起動しません。ファイルは連続した領域に置いてください（書き換えを繰り返したカードは、再初期化してから `tools/mksd_v0.4.sh` で書き込み直してください）。

Linux での FAT32 初期化の例（`/dev/sdX` は SD カードのデバイス。**間違えると他のディスクのデータが消える**ので、`lsblk` で容量と名前を必ず確認すること）:

```sh
lsblk
sudo umount /dev/sdX1
sudo parted -s /dev/sdX mklabel msdos mkpart primary fat32 1MiB 100%
sudo mkfs.vfat -F 32 -n FM11 /dev/sdX1
```

その後、上の表のファイルを `tools/mksd_v0.4.sh` で書き込む。

ローダ（と `tools/mksd_v0.4.sh`）が ROM の CRC を照合します。EX 用と AD2+ 用は別物なので、取り違えないでください（取り違えると動きません）。

## 使い方（概要）

1. SD カードを FAT32 で初期化し、上の表のファイルを置く（`tools/mksd_v0.4.sh` が CRC を確認しながら書き込む）。
2. ビットストリームを SRAM に書き込む:
   ```sh
   openFPGALoader -m build/<ビットストリーム>.fs
   ```
   ビットストリーム（`build/`）はリポジトリに含まれません。次の「ビルド」で作ってください。
3. HDMI をつなぐ。ローダ画面で SD カードと ROM の確認が出たのち、FM-11 のブート画面になる。
4. キーはボードの USB-UART（BL616。Linux では `/dev/serial/by-id/` の `if01`）に 115200 8N1 で送る。`tools/sendkey_v0.1.sh` で矢印や PF キーも送れる。

詳しい手順と確認項目は [docs/FM11AD2P_hw_test_procedure_v0.2.md](docs/FM11AD2P_hw_test_procedure_v0.2.md)（現行の実機環境、UART での画面読み取り、OS-9 標準ディスクを含む）。

## LED の見方

ボードの LED は負論理で、点灯が 1 です。実装は `rtl/tn20k/tn20k_top_v0.24.sv`、詳細は [docs/FM11AD2P_bringup_notes_v0.2.md](docs/FM11AD2P_bringup_notes_v0.2.md) の 3.10 節と [docs/FM11AD2P_hw_test_procedure_v0.2.md](docs/FM11AD2P_hw_test_procedure_v0.2.md) の手順 1 を参照してください。

**ローダ中（起動直後〜ローダ完了前）**

| LED | 意味 |
|---|---|
| LED5, LED4 | ローダ状態コードの下位 2 ビット（01 実行中、02 SD 異常、03 FAT 異常、04 ファイル無し、05 サイズ異常、06 断片化過多、10 完了） |
| LED3 | ローダ完了 |
| LED2 | SDRAM 初期化済み |
| LED1 | PLL2 ロック |
| LED0 | PLL1 ロック |

起動直後は LED0・1・2 が点灯します。LED0/1 が消えたままならクロック、LED2 が消えたままなら SDRAM の異常です。

**ローダ完了後（FM-11 の動作中）**

| LED | 意味 |
|---|---|
| LED5 | FDC アクセス |
| LED4 | HDD アクセス |
| LED3 | サブ CPU が動作中（PC が変化している間） |
| LED2 | メイン CPU が動作中（PC が変化している間） |
| LED1 | SDRAM 準備完了 |
| LED0 | ハートビート（約 1.2 秒周期で点滅） |

アクセスランプは約 40 ms 光り続けます。CPU の LED は、PC が約 40 ms 以上止まる（長い HALT や待機ループ）と消えます。暴走や停止の判断は、LED だけでなく、デバッグ UART の状態行（`M…` `S…`）でも確認してください。

## ビルド

- 合成・配置配線: Gowin EDA（`/usr/local/IDE`）。`tools/pnr_tn20k_v0.1.sh <作業ディレクトリ> <トップ> <版>` が合成から配置配線までを行う（例: `tn20k/tn20k_top_v0.7.sv v0.7`）。
- シミュレーション: Verilator を使う（`rtl/*/test/` と `rtl/top/test/` の `run_*.sh` / `run_*.py`）。
- RTL は SystemVerilog / Verilog、ツールは C と Python、ローダは 6809 アセンブラ（`tools/as09_v0.1.py`）。

試験スクリプトの環境変数（スクリプトはリポジトリの場所を自分で求めるので、絶対パスの設定は要りません）:

| 変数 | 用途 |
|---|---|
| `FM11_EXT` | 試験用の外部資源の親ディレクトリ（`diskimage/fb2hd00.img`、`ROM/` など。自分で用意したもの）。必要なスクリプトだけが要求する |
| `FM11_WORK` | ビルド・出力の作業ディレクトリ（既定 `/tmp/fm11work`） |
| `RTLSIM` / `MATENRO` | 参照した別プロジェクト（RTL-sim、matenro）の作業ツリー。サブ CPU のランダム試験などで使う |

`run_boot_vl_v0.19` 以降、`run_ldr_vl_*`、`run_vid_vl_*` は、`$FM11_WORK` に `ank.bin`（`sdcard/ANK.ROM` のコピー）と `boot_sim.rom`（`sdcard/BOOT.ROM` の 0x3F0 バイトを `0xCC` → `0x39` に書き換えた、メモリ試験を飛ばす試験専用 ROM）が必要です（`run_vid_vl_*` は ANK のパスを引数で渡す）。一部の古い試験（`run_boot_vl_v0.15`、`run_ldr_vl_v0.4` など）は、現行 RTL では失敗します（パス修正前から）。

`rtl/top/test/run_io_top_vl_*.sh` は、先に `tools/as09_v0.1.py` で `subio_v0.1.asm`（`--base 0xC000 --size 16384`）と `mainio_v0.1.asm`（`--base 0x5000 --size 4096`）をアセンブルし、`$FM11_WORK/subio.bin`、`mainio.bin` に置いておく必要があります。

規模の目安（top v0.24・main_top v0.37、Z80 ボード込み）: 論理 83%（17,162 / 20,736）、BSRAM 39 / 46、システム 54 MHz（Fmax 59.0 MHz、違反 0）。配置の単位 CLS は最後に測った top v0.21 で 91%（v0.37 は未記録）。詳細は [docs/FM11AD2P_fpga_resource_v0.4.md](docs/FM11AD2P_fpga_resource_v0.4.md)。

## 構成

```
rtl/subcpu/   自作 MC6809 コア（mc6809u）とマイクロコード表
rtl/sub/      サブ CPU 系（VRAM・CRTC・漢字窓・キー入力）
rtl/top/      メイン系トップ、ストレージ（SD）、試験
rtl/fdc/ dmac/ mdc/ ptm/ io/   FDC(MB8877)・DMAC・HDD(MDC)・PTM(MC6840)・UART/キーボード
rtl/sdram/    SDRAM コントローラとポート調停
rtl/video/    テキスト/グラフィック描画、DVI(TMDS) エンコード
rtl/tn20k/    Tang Nano 20K トップとピン/タイミング制約
rtl/z80/      Z80 ボード（TV80 コアと窓・メールボックス）
os9/          OS-9 側のソフト（xlink、xrun、cpm、etime、Dhrystone など）
loader/       起動ローダ（6809 アセンブラ。SD から ROM を読み込む）
tools/        アセンブラ、SD 書き込み、P&R、図の生成など
docs/         設計書（文書管理台帳.md が目次）
```

設計文書の目次は [文書管理台帳.md](文書管理台帳.md)、ソースは [ソースコード台帳.md](ソースコード台帳.md)、ツールは [ツール台帳.md](ツール台帳.md)。図: [クロック系統図](docs/FM11AD2P_clock_tree_v0.1.png)、[ブロック図](docs/FM11AD2P_block_diagram_v0.1.png)、[SDRAM メモリマップ](docs/FM11AD2P_sdram_map_v0.1.png)。CPU の仕様は [mc6809u 仕様書](docs/FM11AD2P_mc6809u_spec_v0.1.md)。

## ライセンス

RTL・ツール・ローダ・文書は、すべて著作権者 Shin'ichi KAYANUMA による MIT ライセンス（`LICENSE`）。FDC/MDC/SD の RTL の一部は著者自身の Fm11gtk（オリジナル）に由来し、`rtl/sd/sd_spi_v0.1.v` として取り込み済み（外部パス依存なし）。`third_party/shinonome` は東雲フォントで、そのライセンスに従います（`third_party/shinonome/LICENSE`）。

## 注意

- 文書中の `<ROM_DIR>`、`<matenro>`、`<RTL-sim>` は、手元の環境のディレクトリ（ROM 置き場、参照した別プロジェクトの作業ツリー）を表すプレースホルダです。

- 個人の趣味・研究のプロジェクトで、富士通株式会社とは無関係です。「FM-11」は同社の商標です。
- ROM・ディスク・イメージの入手と利用は、各自の責任でお願いします。
- 不具合や間違いは Issue でお知らせください。
