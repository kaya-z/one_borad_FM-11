<!-- TODO.md  版: 0.2（v0.1 から: 12-16 時点に更新。C の状態、E〜J を追加）/ 旧 0.1  作成: 2026-12-12  改版: 2026-12-16 -->
# TODO（ワンボード FM-11 AD2+）

| No. | 内容 | 状態 | 備考 |
|---|---|---|---|
| B | DEMO の暴走の**原因の特定**。旧 p1（暴走する配置）に追跡回路（sub_trace）を載せ、暴走の直前の 128 件を記録する。再ビルドで配置が変わり症状が消える場合は、配置の種を変えて、暴走するビルドを探す。疑い: 先読みバッファ（`pf_*`）の競合、sub ROM の SDRAM 読み出しのタイミング | 未着手（任意） | `docs/FM11AD2P_bsram_collision_postmortem_v0.3.md` §9、`docs/FM11AD2P_subtrace_design_v0.1.md` |
| B0 | 追跡版・配置 0（二重読みなし）の DEMO 試験 | **済**（700 秒止まらず。二重読みの効果は分離できない） | `docs/FM11AD2P_doubleread_design_v0.3.md` §7 |
| B1 | v0.12 に故障注入（`INJECT=1`）して、対照が壊れることを確かめる | 未着手 | `rtl/tn20k/test/run_tn20k_vl_v0.7.sh` |
| C0 | フラッシュを v0.14（追跡なし・二重読みあり）に書き換えるか（いまは v0.13 配置 1） | **済**（12-12、v0.14 配置 1 を書き込み、再構成 3 回と F-BASIC 応答を確認） | `build/fm11_tn20k_top0.21_core0.31_sub0.14_doubleread_notrace_place1_20261212.fs` |
| C | Matenro（Z80）移植（案 Z2）。S0〜S4 は完了。6809 側ソフト: xlink・xrun・cpm・etime・Dhrystone は実機で確認済み。cpm のイメージのドライブ（-i / -w）も 12-16 に実機で確認。 | **ほぼ完了**。残り: 複数配置での確認、zclk に別周波数を使う実機確認 | `docs/FM11AD2P_matenro_port_study_v0.6.md`、`docs/FM11AD2P_z80bd_sw6809_design_v0.4.md` |
| D | 書き込み直後の最初の再構成が、1 回だけローダで止まった件の再発確認 | 観察中 | `kaizen.txt` 2026-12-12 |
| E | Z80 が v0.35 から約 6% 遅くなった件の対策（Z1: z を v の前に、Z2: メインと z のラウンドロビン、Z3: Z80 の読み出しキャッシュ、Z4: 間の短縮） | 未着手（**ユーザーの判断待ち**） | `docs/FM11AD2P_z80_slowdown_study_v0.2.md` §5 |
| F | cpm のイメージ: `-w` 無しでの書き込み拒否の実機確認、PIP が満杯で残す `F8.$$$` の削除（`era b:*.$$$`）の確認 | 未着手 | `docs/FM11AD2P_cpm_fd1_image_study_v0.3.md` §10.8 |
| G | 本家 matenro（feat/cpmimg）との共通部分（cpmengine・cpmimg・cpmdata）を、差が出ないように保つ。直すときは本家の os9/cpm/ と見比べる | 継続（本家側は取り込み済み、main へのマージは本家側の判断） | `docs/FM11AD2P_z80bd_sw6809_design_v0.4.md` §5.9 |
| H | 次の P&R で CLS・FF の個数を記録する（v0.37 は Logic・BSRAM・Fmax のみ）。`.rpt.txt` を build/ に残す | 未着手 | `docs/FM11AD2P_fpga_resource_v0.4.md` |
| I | 全体試験台の早期打ち切り（暴走時に STUCK で終わらせる） | 後回し（ユーザー指示） | `kaizen.txt` |
| J | OS-9 の標準ディスク（`os92hd00_std_v0.1.img`）の実機確認 | 未着手 | `os9/mkstd_os9_v0.1.sh` |
