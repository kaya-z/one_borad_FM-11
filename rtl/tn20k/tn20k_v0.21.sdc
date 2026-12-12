// tn20k_v0.21.sdc  版: 0.21（v0.19/0.20 から: Z80 ボードの TV80 コア内部（レジスタ→レジスタ）を 7 クロックのマルチサイクルにした。コアのレジスタはすべて cen（または ClkEn = cen & ~BusAck）のときだけ更新し、cen は CLKDIV = 7 クロックに 1 回以下。コア直下と i_reg（tv80_reg）の両方を指定。tv80_reg の RegsH/RegsL は分散 RAM（書き込みは CEN のときだけ）なので、行き先にそのピンも加える（get_regs には入らない）。設計: docs/FM11AD2P_z80bd_async_design_v0.1.md）
// tn20k_v0.19.sdc  版: 0.19（v0.18 から: sdclk54 の位相を既定位相 D = 292.5 度にする。注: 内蔵 SDRAM のポートに set_input_delay/set_output_delay を付けると Gowin P&R（1.9.11.03 教育版）が配線中に Segmentation fault で落ちるため I/O 制約は付けない。I/O 遅延は SDF から読む）
create_clock -name sys_clk -period 37.037 [get_ports {sys_clk}]
create_generated_clock -name sys54 -source [get_ports {sys_clk}] -master_clock sys_clk -multiply_by 2 -divide_by 1 [get_nets {sys54}]
create_generated_clock -name clk126 -source [get_ports {sys_clk}] -master_clock sys_clk -multiply_by 14 -divide_by 3 [get_nets {clk126}]
create_generated_clock -name pclk -source [get_nets {clk126}] -master_clock clk126 -divide_by 5 [get_nets {pclk}]
// システム・クロック(54 MHz)と pclk(25.2 MHz)は非同期（設定は 2 段 FF、行取得はトグル同期で受け渡し）
set_clock_groups -asynchronous -group [get_clocks {sys54}] -group [get_clocks {pclk}] -group [get_clocks {clk126}]
set_false_path -from [get_ports {s1}]
create_generated_clock -name sdclk54 -source [get_ports {sys_clk}] -master_clock sys_clk -multiply_by 2 -divide_by 1 -phase 292.5 [get_pins {pll1/CLKOUTP}]
// Z80（TV80）コア内部: cen の間隔 >= 7 クロック
set_multicycle_path -from [get_regs {core/z80bd/cpu/i_tv80_core/* core/z80bd/cpu/i_tv80_core/i_reg/*}] -to [get_regs {core/z80bd/cpu/i_tv80_core/* core/z80bd/cpu/i_tv80_core/i_reg/*}] -setup -end 7
set_multicycle_path -from [get_regs {core/z80bd/cpu/i_tv80_core/* core/z80bd/cpu/i_tv80_core/i_reg/*}] -to [get_regs {core/z80bd/cpu/i_tv80_core/* core/z80bd/cpu/i_tv80_core/i_reg/*}] -hold -end 6
set_multicycle_path -from [get_regs {core/z80bd/cpu/i_tv80_core/* core/z80bd/cpu/i_tv80_core/i_reg/*}] -to [get_pins {core/z80bd/cpu/i_tv80_core/i_reg/Regs*/*}] -setup -end 7
set_multicycle_path -from [get_regs {core/z80bd/cpu/i_tv80_core/* core/z80bd/cpu/i_tv80_core/i_reg/*}] -to [get_pins {core/z80bd/cpu/i_tv80_core/i_reg/Regs*/*}] -hold -end 6
