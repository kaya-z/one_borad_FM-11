#!/bin/sh
# run_tn20k_vl_v0.21.sh  版: 0.21（v0.20 から: 実機 R61 と同じ構成（main_top v0.37・sdram_ports v0.6・fdc v0.6・ptm v0.3・sub v0.15・ldr_regs v0.3・tn20k_top v0.24）。TV80 の代わりに tv80s_cen_stub_v0.1.v（何もしない Z80）を使う。試験台 v0.11。作成: 2026-12-19）
# run_tn20k_vl_v0.20.sh  版: 0.20（v0.19 から: 試験台 v0.10（ZCNT=1 で [ZA] の待ちの内訳）。2026-12-15）
# run_tn20k_vl_v0.19.sh  版: 0.19（v0.18 から: SD イメージを tools/mkfat32_v0.2.py で作る。SDDIR の 8.3 形式でないファイル（*.bak など）は
#   "skip:" を出して入れない（v0.18 以前は KANJI_old_….IMG.bak の 25 バイト名で FAT が 14 バイトずれ、F-BASIC が起動しなかった）。2026-12-14）
# run_tn20k_vl_v0.18.sh  版: 0.18（v0.17 から: 試験台 v0.9（ZCNT）。2026-12-14）
# run_tn20k_vl_v0.17.sh  版: 0.17（v0.16 から: 試験台 v0.8（B5））
# run_tn20k_vl_v0.16.sh  版: 0.16（v0.15 から: 試験台 v0.7（CCPC））
# run_tn20k_vl_v0.15.sh  版: 0.15（v0.14 から: 試験台 v0.6（DUMP））
# run_tn20k_vl_v0.14.sh  版: 0.14（v0.13 から: 試験台 v0.5（CC/FD03/PC の窓出力 CCA・CCB）、--public-flat-rw）
# run_tn20k_vl_v0.13.sh  版: 0.13（v0.12 から: 試験台 v0.4（KEYABS）、環境変数 SDDIR = SD の元ファイルのディレクトリ（既定 sdcard/））
# run_tn20k_vl_v0.12.sh  版: 0.12（v0.11 から: video v0.5（400 ラインの 2 画面目を表示）。作成: 2026-12-12）
# run_tn20k_vl_v0.11.sh  版: 0.11（v0.10 から: main_top v0.33、Z80 ボード v0.3 と CDC 部品 fm11_cdc v0.1。作成: 2026-12-12）
# run_tn20k_vl_v0.10.sh  版: 0.10（v0.9 から: Z80 ボードを v0.2（メールボックスをレジスタに固定）に。作成: 2026-12-12）
# run_tn20k_vl_v0.9.sh  版: 0.9（v0.8 から: Z80 ボード版（main_top v0.32・sdram_ports v0.5・z80/fm11_z80bd v0.1・TV80）。TV80 は環境変数 TV80（既定 <リポジトリ>/ext/tv80/rtl/core）。tv80s_cen.v は作業ディレクトリに生成。作成: 2026-12-12）
# run_tn20k_vl_v0.8.sh  版: 0.8（v0.7 から: 追跡回路なし・二重読みあり版（sub v0.14。sub_trace を CORE から外した）。作成: 2026-12-12）
# run_tn20k_vl_v0.7.sh  版: 0.7（v0.6 から: 二重読み照合版（top v0.21・main_top v0.31・sub v0.13）。INJECT=1 で SDRAM ROM ポートの応答 8 回に 1 回、bit7 を反転させる（照合の試験用。生成物は作業ディレクトリのみ）。作成: 2026-12-11）
# run_tn20k_vl_v0.6.sh  版: 0.6（v0.5 から: sub バス追跡版（top v0.20・main_top v0.30・sub v0.12 + sub_trace v0.1・kbd v0.6・dbg_pc_tx v0.8）。KEYAT に fa を入れると追跡ダンプ [TR] を出す。作成: 2026-12-11）
# run_tn20k_vl_v0.5.sh  版: 0.5（v0.4 から: 実クロックの試験台 tb_tn20k_vl_v0.8.cpp・包み v0.2・gw_prim v0.3（+define+GW_REALCLK）。
#   環境変数 PHASE（0〜29、pclk の位相）・HANGEXIT を試験台へ渡す。作成: 2026-12-11。以下 v0.4 の説明:
# run_tn20k_vl_v0.4.sh  版: 0.4（v0.3 から: コアを BSRAM 衝突対策版（main_top v0.29・sub v0.11・blk_svc v0.3・fdc_mb8877 v0.4・video v0.4）に。環境変数 CORE で差し替え可（旧版との比較用）。以下 v0.3 の説明: v0.2 から: Gowin プリミティブを gw_prim_vl_v0.2.v（BSRAM 衝突の検出、+GWCOLL）に。SIMARGS の追加引数を実行時に渡す。以下 v0.2 の説明: v0.1 から: 試験台 v0.2、ネットリストは Verilator -O3・C++ -O2・-Wno-UNOPTFLAT（ベクタ単位の見かけのループ。ビット単位のループは無いことを SDF で確認済み）、
#   BOOTPATCH=1 でメモリーチェック省略の SD イメージ）  作成: 2026-12-10  ライセンス: MIT
# tn20k_top を tb_tn20k_vl_v0.2.cpp で動かす（RTL または配置配線後ネットリスト fm11.vo）。Gowin プリミティブは rtl/sim/gw_prim_vl_v0.2.v。
# 使い方: run_tn20k_vl_v0.4.sh rtl <作業ディレクトリ> [tn20k トップ（既定 tn20k/tn20k_top_v0.24.sv）]
#         run_tn20k_vl_v0.4.sh vo  <作業ディレクトリ> <fm11.vo>
#   SD イメージは sdcard/ の全ファイルから tools/mkfat32_v0.1.py で作る（<作業>/sd.img）。実行は rtl/subcpu で（RTL が hex を相対パスで読むため）。
#   BOOTPATCH=1: 試験台の SD イメージ上の BOOT.ROM だけ、$53F0（メモリーチェックのパターン書き込み・照合）を RTS にする。
#     チェックの最後のパターンは $0000 で、試験台の SDRAM モデルの初期値も 0 なので、チェック後のメモリー内容は同じ。変わるのは時刻だけ（模擬 33 秒短縮）。
#   環境変数 TMAX・KEYAT・HASHLOG・TRACE は試験台へそのまま渡す。出力は <作業>/sim.out。BUILD_ONLY=1 でビルドだけ。
MODE=$1; W=$2; R=$(cd "$(dirname "$0")/../.." && pwd); ROOT=$(dirname "$R")
[ -n "$W" ] || { echo "usage: $0 rtl|vo <workdir> [file]"; exit 2; }
mkdir -p "$W" || exit 2
CORE=${CORE:-"top/fm11_main_top_v0.37.v top/fm11_storage_v0.2.v subcpu/mc6809u_v0.5.v sub/fm11_sub_v0.15.v loader/ldr_regs_v0.3.v blk/blk_svc_v0.3.v fdc/fdc_pos_v0.1.v fdc/fdc_mb8877_v0.6.v dmac/dmac_v0.2.v mdc/fm11_mdc_v0.2.v io/uart_rx_v0.1.sv io/uart_tx_v0.1.sv io/beep_i2s_v0.1.sv io/dbg_pc_tx_v0.8.sv io/kbd_decode_v0.1.sv io/fm11_kbd_v0.6.sv io/i8251_v0.1.sv sdram/sdram_ctrl_v0.6.sv sdram/sdram_ports_v0.6.sv ptm/ptm6840_v0.3.sv video/fm11_video_v0.5.sv video/tmds_enc_v0.1.sv video/vid_text_v0.3.sv"}
if [ "$MODE" = rtl ]; then
  F="$R/${3:-tn20k/tn20k_top_v0.24.sv}"; for s in $CORE; do F="$F $R/$s"; done; F="$F $R/sd/sd_spi_v0.1.v"
  F="$F $R/z80/fm11_cdc_v0.1.sv $R/z80/fm11_z80bd_v0.3.sv $R/tn20k/test/tv80s_cen_stub_v0.1.v"
  OPT="-O2"
  if [ "$INJECT" = 1 ]; then
    python3 - "$R/sdram/sdram_ports_v0.6.sv" "$W/sdram_ports_inj.sv" <<'PYEOF'
import sys
s = open(sys.argv[1], encoding='utf-8').read()
a = "else if (who == 1) begin rq_ack <= 1; rq_d <= c_rdata; end"
assert a in s
s = s.replace(a, "else if (who == 1) begin rq_ack <= 1; rq_d <= c_rdata ^ ((ij == 3'd0) ? 8'h80 : 8'h00); ij <= ij + 3'd1; end", 1)
k = s.index("    always @(posedge clk) begin")
s = s[:k] + "    reg [2:0] ij = 3'd0;\n" + s[k:]
open(sys.argv[2], 'w', encoding='utf-8').write(s)
PYEOF
    grep -q 'ij <= ij' "$W/sdram_ports_inj.sv" || { echo "inject failed"; exit 2; }
    F=$(echo "$F" | sed "s#$R/sdram/sdram_ports_v0.6.sv#$W/sdram_ports_inj.sv#")
  fi
elif [ "$MODE" = vo ]; then
  [ -f "$3" ] || { echo "no vo: $3"; exit 2; }; F="$3"; OPT="-O3"
else echo "mode?"; exit 2; fi
python3 - "$W/sd.img" "${SDDIR:-$ROOT/sdcard}" "$ROOT/tools/mkfat32_v0.2.py" "${BOOTPATCH:-0}" <<'EOF' || exit 2
import sys, os, importlib.util
sp = importlib.util.spec_from_file_location('mkfat32', sys.argv[3]); m = importlib.util.module_from_spec(sp); sp.loader.exec_module(m)
d = sys.argv[2]; files = []
for n in sorted(os.listdir(d)):
    p = os.path.join(d, n)
    if not os.path.isfile(p): continue
    n83 = m.to_name83(n)
    if n83 is None: print('skip:', n, '(8.3 形式でない)'); continue
    b = bytearray(open(p, 'rb').read())
    if n == 'BOOT.ROM' and sys.argv[4] == '1':
        assert b[0x3F0:0x3F3] == bytes([0xCC, 0x57, 0xAA]); b[0x3F0] = 0x39
    files.append((n83, bytes(b)))
open(sys.argv[1], 'wb').write(m.make_image(files, spc=64))
print('sd.img:', [f[0] for f in files], 'BOOTPATCH', sys.argv[4])
EOF
verilator --cc --exe --build -j 8 $OPT --public-flat-rw --x-assign 0 --x-initial 0 -Wno-fatal -Wno-lint -Wno-style -Wno-DEFPARAM -Wno-UNOPTFLAT --top-module sim_top -I$R/subcpu -Mdir "$W/obj" --no-timing \
  -CFLAGS "-DVTOP_H='\"Vsim_top.h\"' -DVTOP=Vsim_top -O2" +define+GW_REALCLK $R/sim/gw_prim_vl_v0.3.v $R/tn20k/test/sim_tn20k_wrap_v0.2.sv $F "$R/tn20k/test/${TB:-tb_tn20k_vl_v0.10.cpp}" > "$W/build.log" 2>&1 || { tail -30 "$W/build.log"; exit 2; }
[ "$BUILD_ONLY" = 1 ] && exit 0
cd "$R/subcpu" && "$W/obj/Vsim_top" +IMG="$W/sd.img" $SIMARGS > "$W/sim.out" 2>&1; echo "exit $?"
