<!-- TODO.md  版: 0.1  作成: 2026-12-12 -->
# TODO（ワンボード FM-11 AD2+）

| No. | 内容 | 状態 | 備考 |
|---|---|---|---|
| B | DEMO の暴走の**原因の特定**。旧 p1（暴走する配置）に追跡回路（sub_trace）を載せ、暴走の直前の 128 件を記録する。再ビルドで配置が変わり症状が消える場合は、配置の種を変えて、暴走するビルドを探す。疑い: 先読みバッファ（`pf_*`）の競合、sub ROM の SDRAM 読み出しのタイミング | 未着手（任意） | `docs/FM11AD2P_bsram_collision_postmortem_v0.3.md` §9、`docs/FM11AD2P_subtrace_design_v0.1.md` |
| B0 | 追跡版・配置 0（二重読みなし）の DEMO 試験 | **済**（700 秒止まらず。二重読みの効果は分離できない） | `docs/FM11AD2P_doubleread_design_v0.3.md` §7 |
| B1 | v0.12 に故障注入（`INJECT=1`）して、対照が壊れることを確かめる | 未着手 | `rtl/tn20k/test/run_tn20k_vl_v0.7.sh` |
| C0 | フラッシュを v0.14（追跡なし・二重読みあり）に書き換えるか（いまは v0.13 配置 1） | **済**（12-12、v0.14 配置 1 を書き込み、再構成 3 回と F-BASIC 応答を確認） | `build/fm11_tn20k_top0.21_core0.31_sub0.14_doubleread_notrace_place1_20261212.fs` |
| C | Matenro（Z80）移植（案 Z2）。S0 方式の確定（完了: Z80 の 64KB は 6809 から独立）→ S1 単体試験（完了: PASS、`docs/FM11AD2P_z80bd_s1_design_v0.1.md`）→ S2 組み込み（完了: 統合シム PASS、`docs/FM11AD2P_z80bd_s2_design_v0.1.md`）→ S3 資源・タイミング（完了: 違反 0、CLS 89%）→ S4 実機（SRAM で確認済み） | S2・S3 完了。実機（SRAM）でも Z80 動作を確認。CDC 版（`*IRQ9`・zclk 分離）も実機（SRAM）で確認。6809 側: X1 完了（xlink 窓版が実機で動作、`docs/FM11AD2P_z80bd_sw6809_design_v0.2.md`）、残りは X2 xrun・X3 cpm。残り: 複数配置での確認、zclk に別周波数を使う実機確認、フラッシュ化、6809 側ソフト（xlink・cpm） | `docs/FM11AD2P_matenro_port_study_v0.6.md` |
| D | 書き込み直後の最初の再構成が、1 回だけローダで止まった件の再発確認 | 観察中 | `kaizen.txt` 2026-12-12 |
