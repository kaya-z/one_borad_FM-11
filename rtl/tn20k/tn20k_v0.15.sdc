// tn20k_v0.5.sdc  版: 0.5（v0.4 から: SDRAM クロック sdclk54（CLKOUTP、180 度）を matenro の tn20k.sdc 同様に生成クロックとして定義）
// tn20k_v0.3.sdc  版: 0.1  作成: 2026-12-06  タイミング制約（Gowin SDC）。ピン割り当ては tn20k_v0.1.cst（未作成。公式回路図が必要）
create_clock -name sys_clk -period 37.037 [get_ports {sys_clk}]
create_generated_clock -name sys54 -source [get_ports {sys_clk}] -master_clock sys_clk -multiply_by 2 -divide_by 1 [get_nets {sys54}]
create_generated_clock -name clk126 -source [get_ports {sys_clk}] -master_clock sys_clk -multiply_by 14 -divide_by 3 [get_nets {clk126}]
create_generated_clock -name pclk -source [get_nets {clk126}] -master_clock clk126 -divide_by 5 [get_nets {pclk}]
// システム・クロック(54 MHz)と pclk(25.2 MHz)は非同期（設定は 2 段 FF、行取得はトグル同期で受け渡し）
set_clock_groups -asynchronous -group [get_clocks {sys54}] -group [get_clocks {pclk}] -group [get_clocks {clk126}]
set_false_path -from [get_ports {s1}]
create_generated_clock -name sdclk54 -source [get_ports {sys_clk}] -master_clock sys_clk -multiply_by 2 -divide_by 1 -phase 180 [get_pins {pll1/CLKOUTP}]
