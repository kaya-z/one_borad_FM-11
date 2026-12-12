<!-- FM11AD2P_z80bd_sw6809_design_v0.2.md  版: 0.2  作成: 2026-12-12 -->
# Z80 ボードの 6809 側ソフト（xlink・xrun・cpm）移植設計 v0.2

## 1. 目的と前提

- 対象 OS: **富士通純正 OS-9 Level 2**（`OS-9/os92_2d.img`、v1.2J）。ユーザー決定（2026-12-12）。
- 元: Matenro（`/export/nas/archives/matenro/os9/`）の `xlink`（ドライバ 248 行）、`x0`（デスクリプタ）、`xrun.asm`（383 行）、`cpm/`（`cpm.asm` 838 行 ほか）。
  Matenro は NitrOS-9 の定義と sim09 向け。Z80 のメモリが OS-9 の RAM（SMMU）だった。
- 本機の Z80 ボード（案 Z2、`FM11AD2P_z80bd_s1_design_v0.1.md` と `..._async_design_v0.2.md`）は、
  **Z80 の 64KB が 6809 から独立**で、6809 は窓（`$FDB0-$FDBF`）とメールボックスで触る。割り込みは `*IRQ9`。

## 2. 差分（Matenro → 本機）

| 項目 | Matenro | 本機 | 対応 |
|---|---|---|---|
| レジスタの場所 | `$FFCA-$FFCE`（I/O ページ。ユーザー状態から見える） | `$FDB0-$FDBF`（FM-11 の OS-9 では I/O が MMR の外で、ユーザー状態から直接は触れない。検討書 v0.6 問題 5） | **ドライバ経由**にする（§3） |
| Z80 のメモリ | OS-9 の空き RAM を `F$AlHRAM` で確保、SMMU で割り当て | ボード内の独立 64KB | `F$AlHRAM`・SMMU を全部やめる。窓で読み書き |
| 窓 | 24 ビット物理アドレス（`XE_WA`、`XE_WD`、自動 +1） | 16 ビット（WAH/WAL）。WDAT は自動 +1、読みは先読み | 番地の設定が簡単になる（`setwin` が 2 バイトの書き込みに） |
| 窓の待ち | なし | STAT bit4 が 0 になるのを待つ | 読み書きのたびに待つ（ドライバ内で 1 回ずつ） |
| ドアベル（Z80 → 6809） | Z80 の `OUT (02H)`、6809 は XSTAT bit0 | Z80 の `OUT (01H)`、6809 は STAT bit0（`s2m_pend`）。確認応答は STAT に書く | シムのポート番号だけ変える（02H → 01H） |
| 割り込み | `F$IRQ` でポーリング表に登録 | `*IRQ9`（`mb_irq_n[9]`）。要因は STAT bit0、許可は CTL bit4 | 純正 OS-9 の IRQ の入れ方を調べる（§5 の未確認 1） |
| 起動・停止 | XCTL bit0 | CTL bit0 RUN、bit7 リセット | 読み替え |
| ID | XID（1 = Z80、2 = 8088） | `$FDB2` = `$01` | 同じ（1 = Z80）。8088 は対象外 |
| BDOS の要求ブロック | Z80 RAM の `$FC80`（RQ）。Z80 が RQ+12 をポーリング | 同じ（Z80 の RAM は独立で、窓から読み書き） | **そのまま使える** |

## 3. 構成（案）

```
ユーザー: xrun / cpm（OS-9 のコマンド）
   │  I$GetStt / I$SetStt（パス = /x0）
   ▼
ドライバ xlink（システム状態）  ──  $FDB0-$FDBF（窓・CTL・STAT・メールボックス）
   │                              └─ *IRQ9 → ドアベル待ちのプロセスを起こす
   ▼
Z80 ボード（64KB 独立）
```

ドライバの呼び出し（SetStat／GetStat のコード。番号は仮）:

| コード | 動作 | 引数 |
|---|---|---|
| `SS.XInfo`（$B0） | ID、窓の最大長、IRQ の回数を返す | — |
| `SS.XWait`（$B1） | ドアベル（STAT bit0）を待つ。時間切れあり | X = tick |
| `SS.XCtl`（$B2、新規） | CTL を書く（RUN、HOLD、リセット、IEN） | A = 値 |
| `SS.XPut`（$B3、新規） | ユーザーのバッファ → Z80 のメモリ | U = Z80 の番地、X = バッファ、Y = 長さ |
| `SS.XGet`（$B4、新規） | Z80 のメモリ → ユーザーのバッファ | 同上 |
| `SS.XAck`（$B5、新規） | STAT に書いてドアベルを確認応答 | — |

- バッファの受け渡しは、OS-9 の `F$Move`（ユーザーのタスクとシステムのタスクの間）で 1 回に 64〜256 バイトずつ中継する。
- Z80 の窓アクセスの 1 バイトは、STAT のポーリングを含めて数十サイクル。64KB の読み込みは数秒（検討書の見込み）。

## 4. 作業の段階

| 段階 | 内容 | 確認 |
|---|---|---|
| X0 | 純正 OS-9 の調査: ①システム・コールの一覧（`F$Move`、`F$IRQ` 相当）、②ドライバ・デスクリプタの書式、③I/O（`$FDxx`）をシステム状態から触れること、④IRQ のポーリング表 | `OS-9/os92_2d_vol.dsk` の `DEFS`、既存ドライバの逆アセンブル |
| X1 | `xlink`（窓版）・`x0` を書く。a09 でアセンブル。Fm11gtk ではなく、**本機のシミュレーション**で `/x0` を開いて `SS.XInfo` が ID = 1 を返す | tn20k 統合シム（OS-9 起動後） |
| X2 | `xrun`: `hello.com` を `SS.XPut` で $0100 へ書き、`SS.XCtl` で起動。コンソール出力はメールボックス経由（S2M） | 統合シム |
| X3 | `cpm`: BDOS の代行（コンソール、ファイル入出力）。シムのポート番号を 02H → 01H に変える | `hello.com`、`fileio` などの試験 |
| X4 | 実機（SRAM） | ユーザーの指示があってから |

## 5. X0 の調査結果（2026-12-12）

調べたもの: `OS-9/os92_2d_vol.dsk`（展開して `/DEFS/SOURCE/` の記述子ソースを読む）と、その `OS9Boott`（24055 バイト、モジュール 41 個）。

| 項目 | 結果 |
|---|---|
| OS の構成 | 標準の OS-9 Level 2: `OS9p2`、`OS9p3`、`Init`、`Clock`、`IOMan`、`PipeMan`、`RBF`、`SCF`、ドライバ `Disk`・`Hard`・`VTerm`・`UART`・`Prter`、記述子 `D0`・`HD0`・`Term`・`W1`〜 など |
| システム・コールの番号 | NitrOS-9 の定義と同じ番号体系と判断: `Disk`・`Hard`・`UART`・`VTerm` が `$2A`（`F$IRQ`）を、`VTerm` ほかが `$38`（`F$Move`）、`$08`（`F$Send`）、`$0A`（`F$Sleep`）を呼んでいる。ドライバの入口表（INIT／READ／WRITE／GETSTA／PUTSTA／TERM）は Matenro の `xlink` と同形 |
| **IRQ（未確認 1）** | **解決**: 実機の純正ドライバが `F$IRQ`（ポーリング表への登録）を使うので、`xlink` の IRQ 部はそのまま使える。パケット（flip、mask、priority）は STAT（`+1`）bit0 = `s2m_pend` に合わせる |
| **F$Move（未確認 2）** | 純正ドライバ（`VTerm`）が使うので同じ番号で呼べる。呼び方は a09 での試験で確かめる（X1） |
| **I/O アドレスの指定（未確認 3）** | **解決**: 純正の記述子（`/DEFS/SOURCE/Mouse`、`Term`）は `FCB $0F`（IOBlock = 物理の最上位ブロック）、`FDB A.xxx`（番地）で書く。例: マウス `$FD17`、端末 `$FF00`。したがって `x0` は `FCB $0F` と `FDB $FDB0` にすればよい。ドライバは `V.PORT` で `$FDB0` を見る（システム状態） |
| 定義ファイル（未確認 4） | 純正の定義（`os9defs`、`os9sysdefs.lii`、`os9iodefs`、`os9rbfdefs`、`os9scfdefs`）は、このボリュームには入っていない。NitrOS-9 の `defs/`（`/export/nas/archives/sim09/os9/nitros9-code/defs/`）を使う。番号の違いは、X1 で `xlink` を実際に載せて確かめる |
| OS-9 の起動時間（未確認 5） | 未調査（X1 の統合シム試験の前に測る） |

**結論**: Matenro の `xlink` は、①`F$AlHRAM`・SMMU を捨てる、②窓の呼び出しを追加する、③`x0` の番地を `$FDB0`・IOBlock `$0F` にする、の 3 点の変更で移せる見込み。ユーザー側の `xrun`・`cpm` は、レジスタ直アクセスをドライバ経由の GetStat／SetStat に置き換える。

## 5.1 X1 の結果（2026-12-12）

- 作成: `os9/xlink_v0.1.asm`（ドライバ 560 バイト）、`os9/x0_v0.1.asm`（記述子 57 バイト）、`os9/defsfile_v0.1`、`os9/build_os9_v0.1.sh`。
- a09 でアセンブル: エラー 0。モジュールのヘッダ（同期 `87CD`、ヘッダ・パリティ、CRC `800FE3`）、型（ドライバ `E1`、記述子 `F1`）を確認した。
- 窓の呼び出し: SetStat `$B2` XCtl・`$B3` XPut・`$B5` XAck、GetStat `$B0` XInfo・`$B1` XWait・`$B4` XGet（引数は Z80 の番地 = R$U、ユーザーのバッファ = R$X、長さ = R$Y）。64 バイトずつ `F$Move` で中継し、1 バイトごとに STAT bit4 を待つ。
- **未確認**: OS-9 上で実際に動かす試験は、まだ（X1 の後半）。`/x0` を開いて `SS.XInfo` が ID = 1 を返し、`XPut`→`XGet` で同じバイト列が戻ることを、統合シミュレーション（OS-9 起動済み）か実機で確かめる必要がある。この試験は、OS-9 のディスク・イメージに `xlink`・`x0`・試験コマンドを入れる作業が前提。

## 5.2 X1 の試験（2026-12-12）

- 実機（SRAM）に、キー入力（`os9push_v0.1.py`）で `x0`・`xlink`・`xtest` を送って試験。`ID = 1  OK` までは進んだが、XPut で OS-9 が停止した（PC が `$0028` に固定）。
- 原因は 3 つ（いずれも `xlink` の誤り）: ①`F$Move` の引数（正しくは X = 元、Y = 長さ、U = 先）、②`D.Proc`・`D.SysTsk` を直接ページで読んでいた（純正 VTerm は拡張アドレス）、③窓の入出力で Y（パス記述子）を壊したまま戻していた。
- 切り分け: Fm11gtk の私的な複製（`$FDB0` の窓モデルと命令履歴を足したもの。複製は削除済み）に OS-9 を起動し、同じ停止を再現した。命令履歴で、カーネルの `F$Move` のコピー・ループが Y = `$3753` から減る様子から、引数の誤りに気づいた。
- 修正後の `xlink`（636 バイト）で、エミュレータ（窓モデル）では `xtest` の 3 項目（ID、窓の書き・読み戻し、M2S0 → S2M0 = `$42`）がすべて OK。
- ファイルの届け方: キー入力で送る方式（遅く、取りこぼしあり）をやめ、**ディスク・イメージにファイルを書き込む**方式に変えた（`os9/mkimg_os9_v0.1.sh`。Fm11gtk で OS-9 を起動してイメージの中に作る）。出力 `build/os92hd00_xlink_v0.1.img` は、別に起動して `x0`・`xlink`・`xtest` を `load` できることを確認した。
- **実機（SRAM、`build/os92hd00_xlink_v0.1.img` を SD に置いて OS-9 を起動）で、`xtest` の 3 項目がすべて OK**（ID = 1、窓の書き・読み戻し、M2S0 → 実 Z80 → S2M0 = `$42`。外部動作ヨシ）。X1 完了。割り込み経由の待ち（IEN と `*IRQ9`）は、`xtest` が STAT のポーリングで足りた（XWait は先に STAT を見る）ため、割り込みの経路そのものは未試験。

## 5.3 X2 xrun（2026-12-12）

- 作成: `os9/xrun_v0.1.asm`（710 バイト。Matenro の `xrun` の窓版）、Z80 の試験プログラム `os9/sumz80_v0.1.asm`（91 バイト。Matenro の `sumz80` を本機のポートに直したもの。`$04` = M2S0 読み、`$08`/`$09` = S2M0/S2M1 書き、`$00` = ack、`$01` = 6809 へドアベル）。
- 使い方: `xrun [-l=hex] ファイル [n]`。`n` を付けると、Z80 の ready を待ち、M2S0 = n、DOOR を鳴らし、S2M0-3 を表示する。
- `xlink` の変更: TERM は、Z80 を止めず（RUN を残し）、IEN だけ落とす。`xrun` が終わっても Z80 は走り続ける。再び `/x0` を開くと、INIT がリセットする。
- エミュレータ（私的な複製の窓モデルと、sumz80 を模した応答）での試験: `xrun sumz80 10` → `reply: 37 00 00 00`、`200` → `84 4E 00 00`、`n` なし → `Z80 started`。
- **実機（SRAM）で確認**: `xrun /d0/sumz80 10` → `reply: 37 00 00 00`、`200` → `84 4E 00 00`（外部動作ヨシ）。実機では、ドアベルを待つ `SS.XWait` が、実際に IEN を入れて `*IRQ9` で起こされる経路（X1 では通っていない）を初めて使い、これが通った。
- イメージ: `build/os92hd00_xlink_v0.2.img`（x0、xlink、xtest、xrun、sumz80 入り）。

## 5.4 X3 cpm（2026-12-12）

- 作成: `os9/cpm/cpm_v0.1.asm`（8215 バイト）、`cpmengine_v0.1.asm`・`cpmdefs_v0.1.asm`・`cpmdata_v0.1.asm`（Matenro の `os9/cpm` から。MIT）、`z80shim_v0.1.asm`・`shims_v0.1.inc`（Z80 側の BDOS 入口。ドアベルを `OUT (01H)` に変更）、試験用 `os9/hello_v0.1.asm`（BDOS 9・1・2 を使う .COM）。
- 変更点: Z80 専用（8088・68K・グラフィックと、その分岐を除いた）。レジスタ直アクセスをやめ、ドライバ `/x0` の XInfo・XCtl・XAck・XWait と、窓の XPut・XGet に置き換えた（番地は 16 ビット）。`/x0` が開けなければ `no Z80 or 8088 sub CPU`。
- エミュレータの Z80 は偽（模擬応答）で、BDOS の往復は試験できない。a09 でエラー 0 までを確認。**実機（SRAM）で `cpm /d0/hello` が動作**（Hello 表示、1 文字入力と出力、bye、プロンプトへ復帰。外部動作ヨシ）。
- イメージ: `build/os92hd00_xlink_v0.3.img`（x0、xlink、xrun、sumz80、cpm、hello 入り）。実機の手順: `load /d0/x0`、`load /d0/xlink`、`load /d0/cpm`、`cpm /d0/hello`。

## 5.5 X3 続き: 純正 CP/M ツールの実機試験（2026-12-12）

- イメージ `build/os92hd00_cpm_v0.2.img`（`private/CPM` の asm・ddt・ed・pip・stat・load・dump0 入り）。実機（SRAM）で次を確認（外部動作ヨシ）: `stat`（`A: R/W, Space: 3984k`）、`asm`（`dump.asm` のアセンブル）、`load`、`pip`（テキスト・バイナリのコピー）、`ed`（`copy.asm` の編集）、`dump0`（元の DUMP.COM。`hello` の 16 進表示が正しい）、`ddt`（`d`・`l`・`g`）。
- 不具合に見えたもの: `dump.asm` から作った `dump.com` が暴走。原因は、アーカイブの `DUMP.ASM` 自体が壊れていたこと（OPNMSG 以降が `E5` の連続）で、`cpm` の不具合ではない。
- 実機の操作は、画面ダンプ（キーボード UART に `0xFD`、デバッグ UART に `[SCR]`）を私が読んで進める。
- Turbo Pascal 3.01A（`build/os92hd00_turbo_v0.1.img`、`cpm turbo.com`）: 起動（Microbee VDU、メニュー表示）、`w cmdlin` で読み込み、`r` でコンパイル（27 行、コード 78 バイト）と実行、`q` で OS-9 に戻る、まで実機で確認（外部動作ヨシ）。追加の確認: 自作の `fact.pas`（OS-9 の build で作成）の結果表示（`Sum 1..10 = 55`、`1 squared = 1` ... `5 squared = 25`）。未試験: エディタ（`e`）、ファイルの保存（`s`）、`TURBO.OVR` を使う機能。

## 5.6 Turbo Pascal の保存の不具合と修正（2026-12-12）

- 症状: Turbo の `s`（保存）で `Directory full`。
- 原因（cpm 側の 2 点）:
  1. テキスト変換用の一時ファイル名 `$CPMT1` を、純正 OS-9 L2 は作れない。作成に失敗すると、テキスト（`.PAS` など）が、バイナリの共有パスとして扱われていた（保存したファイルに `^Z` の埋めが残る）。
  2. 共有表の項目を消す `shkill` が、開いたままのパスを閉じていなかった。Turbo は読んだファイルを閉じず、FCB を作り直して名前変更（BDOS 23）するので、元ファイルの削除が `E$Share`（#253）になった。
- 修正（`os9/cpm/cpmengine_v0.1.asm`）: 一時ファイル名を `ZCPMT1`〜に変更。`shkill` で開いたままのパスを閉じる。名前変更の中で `E$Share` なら、表にある開いたパスを全部閉じて再試行（`closeall`）。名前変更の前に FCB を閉じる。
- 調べ方: シミュレータ担当が Fm11gtk に Z80 ボードのモデル（`src/Z80Bd.cpp`、実 Z80 を実行）を追加し、エミュレータで再現できた。開いたパスと閉じたパスをメモリに記録し、ディスク・イメージから取り出して原因を確定した。`--keys` の待ち記号 `~` も追加された。
- 確認: エミュレータで保存（`FACT.PAS` と `FACT.BAK`、OS-9 のテキスト形式）。実機（SRAM、`build/os92hd00_turbo_v0.6.img`）で、編集（`e`、`^KD`）、保存（`s`）、翻訳、`list FACT.PAS` で編集した行を含む正しい内容（外部動作ヨシ）。
- 新 cpm での再試験（2026-12-12、エミュレータ。`build/os92hd00_cpm_v0.3.img`）: `pip`（t.asm → t2.asm）、`asm`（t.asm → t.hex）、`load`（t.com、BYTES READ 0015）、`cpm t.com`（`Hello ASM`）、`dump0`（t.com の 16 進が正しい）、`stat`、`ed`（`#a`、`i`、`^Z`、`e` で保存。`T2.ASM` に追加行、`T2.BAK` に元の内容）が OK。実機（SRAM、`build/os92hd00_cpm_v0.3.img`）でも、pip・asm・load・cpm t.com・dump0・ed（T2.BAK と T2.ASM）・ddt（d コマンド）が同じ結果（外部動作ヨシ）。

## 6. 版

| 版 | 日付 | 内容 |
|---|---|---|
| 0.1 | 2026-12-12 | 新規（差分、構成案、段階） |
| 0.2 | 2026-12-12 | §5 を X0 の調査結果に差し替え（IRQ・I/O アドレスは解決） |
