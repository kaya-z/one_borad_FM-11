#!/bin/sh
# run_io_vl_v0.3.sh 版0.2: キーボード + i8251 単体試験のビルドと実行
R=/export/nas/archives/FM-11/one_borad_FM-11/rtl; W=${W:-/tmp/claude-1000/s/850502319243/scratchpad/io1}
verilator --cc --exe --build -j 8 -O2 -Wno-fatal -Wno-lint -Wno-style --top-module io_test_top -Mdir $W --no-timing \
 $R/io/uart_rx_v0.1.sv $R/io/uart_tx_v0.1.sv $R/io/kbd_decode_v0.1.sv $R/io/fm11_kbd_v0.3.sv $R/io/i8251_v0.1.sv $R/io/test/io_test_top_v0.3.sv $R/io/test/tb_io_vl_v0.2.cpp >$W.log 2>&1 || { tail -20 $W.log; exit 1; }
$W/Vio_test_top
