#!/bin/sh
# gwsyn_v0.1.sh  版: 0.1  作成: 2026-12-06
# 目的: Gowin EDA(GowinSynthesis, /usr/local/IDE/bin/gw_sh)で、1 つのモジュールを Tang Nano 20K 用(GW2AR-18C)に合成し、
#       論理(LUT+ALU)・レジスタ・BSRAM・Fmax(合成見積り)を 1 行で出す。配置配線はしない。
# 使い方: gwsyn_v0.1.sh 名前 トップモジュール ファイル...
#   例:   gwsyn_v0.1.sh sdspi sd_spi rtl/sd_spi.v
# 作業ディレクトリ: ${GWSYN_WORK:-$HOME/gwsyn_work}/gw_<名前>(終わったら呼び出し側で削除すること)
# 注意: yosys の synth_gowin は Gowin EDA より 25〜60% 小さく出るので、見積りには使わない(docs/FM11AD2P_resource_estimate_v0.1.md §1)。
n=$1; top=$2; shift 2
# 相対パスは作業ディレクトリへ移る前に絶対パスにする
abs=""; for f in "$@"; do abs="$abs $(readlink -f "$f")"; done
d=${GWSYN_WORK:-$HOME/gwsyn_work}/gw_$n; mkdir -p "$d"; cd "$d" || exit 1
{ echo "set_device GW2AR-LV18QN88PC8/I7 -name GW2AR-18C"
  for f in $abs; do echo "add_file -type verilog $f"; done
  echo "set_option -top_module $top"; echo "set_option -verilog_std sysv2017"; echo "set_option -output_base_name $n"
  echo "set_option -use_jtag_as_gpio 1"; echo "set_option -use_sspi_as_gpio 1"; echo "set_option -use_mspi_as_gpio 1"
  echo "set_option -use_ready_as_gpio 1"; echo "set_option -use_done_as_gpio 1"; echo "set_option -use_cpu_as_gpio 1"
  echo "run syn"; } > build.tcl
QT_QPA_PLATFORM=minimal timeout 250 /usr/local/IDE/bin/gw_sh build.tcl > run.log 2>&1
PYTHONIOENCODING=utf-8 python3 -I - "$n" <<'PY'
import re, html, sys
n = sys.argv[1]
try:
    t = open('impl/gwsynthesis/%s_syn.rpt.html' % n, encoding='utf-8', errors='replace').read()
except Exception:
    print(n, 'FAILED (see run.log)'); sys.exit(1)
k = 'Resource Utilization Summary'
i = t.find(k, t.find(k) + 30)            # 最初の出現は目次
s = t[i:i + 4000]
s = re.sub(r'</t[dh]>', ' | ', s); s = re.sub(r'</tr>', '\n', s); s = re.sub(r'<[^>]+>', '', s)
s = re.sub(r'\s+', ' ', html.unescape(s).replace('\xa0', ' '))
lg = re.search(r'Logic \| ([^|]*)\|', s); rg = re.search(r'Register \| (\d+) /', s); bs = re.search(r'BSRAM \| (\d+) /', s)
fm = re.search(r'Max Frequency Summary.*?\| [\d.]+\(MHz\) \| ([\d.]+)\(MHz\)', s)   # 2 番目 = 実際の Fmax(合成見積り)
print(n, 'logic', lg.group(1).strip() if lg else '?', 'FF', rg.group(1) if rg else '?', 'BSRAM', bs.group(1) if bs else '?', 'Fmax', fm.group(1) if fm else '?')
PY
