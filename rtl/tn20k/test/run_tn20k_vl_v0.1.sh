#!/bin/sh
# run_tn20k_vl_v0.1.sh  版: 0.1  作成: 2026-12-10  ライセンス: MIT
# tn20k_top を tb_tn20k_vl_v0.1.cpp で動かす（RTL または配置配線後ネットリスト fm11.vo）。Gowin プリミティブは rtl/sim/gw_prim_vl_v0.1.v。
# 使い方: run_tn20k_vl_v0.1.sh rtl <作業ディレクトリ> [tn20k トップ（既定 tn20k/tn20k_top_v0.19.sv）]
#         run_tn20k_vl_v0.1.sh vo  <作業ディレクトリ> <fm11.vo>
#   SD イメージは sdcard/ の全ファイルから tools/mkfat32_v0.1.py で作る（<作業>/sd.img）。実行は rtl/subcpu で（RTL が hex を相対パスで読むため）。
#   環境変数 TMAX・KEYAT は試験台へそのまま渡す。出力は <作業>/sim.out。
MODE=$1; W=$2; R=$(cd "$(dirname "$0")/../.." && pwd); ROOT=$(dirname "$R")
[ -n "$W" ] || { echo "usage: $0 rtl|vo <workdir> [file]"; exit 2; }
mkdir -p "$W" || exit 2
CORE="top/fm11_main_top_v0.28.v top/fm11_storage_v0.2.v subcpu/mc6809u_v0.5.v sub/fm11_sub_v0.10.v loader/ldr_regs_v0.2.v blk/blk_svc_v0.2.v fdc/fdc_pos_v0.1.v fdc/fdc_mb8877_v0.3.v dmac/dmac_v0.2.v mdc/fm11_mdc_v0.2.v io/uart_rx_v0.1.sv io/uart_tx_v0.1.sv io/beep_i2s_v0.1.sv io/dbg_pc_tx_v0.7.sv io/kbd_decode_v0.1.sv io/fm11_kbd_v0.5.sv io/i8251_v0.1.sv sdram/sdram_ctrl_v0.6.sv sdram/sdram_ports_v0.4.sv ptm/ptm6840_v0.2.sv video/fm11_video_v0.3.sv video/tmds_enc_v0.1.sv video/vid_text_v0.3.sv"
if [ "$MODE" = rtl ]; then
  F="$R/${3:-tn20k/tn20k_top_v0.19.sv}"; for s in $CORE; do F="$F $R/$s"; done; F="$F $R/sd/sd_spi_v0.1.v"
  OPT="-O2"
elif [ "$MODE" = vo ]; then
  [ -f "$3" ] || { echo "no vo: $3"; exit 2; }; F="$3"; OPT="-O1"
else echo "mode?"; exit 2; fi
python3 - "$W/sd.img" "$ROOT/sdcard" "$ROOT/tools/mkfat32_v0.1.py" <<'EOF' || exit 2
import sys, os, importlib.util
sp = importlib.util.spec_from_file_location('mkfat32', sys.argv[3]); m = importlib.util.module_from_spec(sp); sp.loader.exec_module(m)
d = sys.argv[2]; files = []
for n in sorted(os.listdir(d)):
    p = os.path.join(d, n)
    if not os.path.isfile(p): continue
    b, e = os.path.splitext(n); files.append(((b.upper().ljust(8) + e[1:].upper().ljust(3)), open(p, 'rb').read()))
open(sys.argv[1], 'wb').write(m.make_image(files, spc=64))
print('sd.img:', [f[0] for f in files])
EOF
verilator --cc --exe --build -j 16 $OPT --x-assign 0 --x-initial 0 -Wno-fatal -Wno-lint -Wno-style -Wno-DEFPARAM --top-module sim_top -I$R/subcpu -Mdir "$W/obj" --no-timing \
  -CFLAGS "-DVTOP_H='\"Vsim_top.h\"' -DVTOP=Vsim_top -O1" $R/sim/gw_prim_vl_v0.1.v $R/tn20k/test/sim_tn20k_wrap_v0.1.sv $F "$R/tn20k/test/tb_tn20k_vl_v0.1.cpp" > "$W/build.log" 2>&1 || { tail -30 "$W/build.log"; exit 2; }
cd "$R/subcpu" && "$W/obj/Vsim_top" +IMG="$W/sd.img" > "$W/sim.out" 2>&1; echo "exit $?"
