// sim_tn20k_wrap_v0.2.sv  版: 0.2（v0.1 から: 入力 pclk_ext を追加。gw_prim_vl_v0.3.v の GW_REALCLK で CLKDIV の出力（pclk）になる）  作成: 2026-12-11  ライセンス: MIT
// シミュレーション専用の包み: tn20k_top（RTL またはネットリスト）の双方向ピン IO_sdram_dq を内部の 3 状態網にする。
// 理由: Verilator 5.006 はトップ階層の inout を 3 状態として扱えない（__en/__out を出さない）。内部の 3 状態は解決できる。
// SDRAM モデル（試験台）は dq_ext_en のビットだけ dq_ext を駆動する。dq_pin は網の値（FPGA が駆動していれば FPGA の値）。
module sim_top(
    input  wire sys_clk, input wire s1, input wire s2, input wire hdmi_hpd, input wire sd_miso, input wire uart_rx, input wire rs_rx, input wire pclk_ext,
    output wire [5:0] led, output wire tmds_clk_p, tmds_clk_n, output wire [2:0] tmds_d_p, tmds_d_n,
    output wire O_sdram_clk, O_sdram_cke, O_sdram_cs_n, O_sdram_cas_n, O_sdram_ras_n, O_sdram_wen_n, output wire [3:0] O_sdram_dqm, output wire [10:0] O_sdram_addr, output wire [1:0] O_sdram_ba,
    output wire sd_clk, sd_mosi, sd_cs, output wire rs_tx, uart_tx, pa_en, hp_bck, hp_ws, hp_din,
    input  wire [31:0] dq_ext, input wire dq_ext_en, output wire [31:0] dq_pin);
    wire [31:0] dq;
    assign dq = dq_ext_en ? dq_ext : 32'bz;
    assign dq_pin = dq;
    tn20k_top u(.sys_clk(sys_clk), .s1(s1), .s2(s2), .hdmi_hpd(hdmi_hpd), .sd_miso(sd_miso), .uart_rx(uart_rx), .rs_rx(rs_rx), .led(led),
        .tmds_clk_p(tmds_clk_p), .tmds_clk_n(tmds_clk_n), .tmds_d_p(tmds_d_p), .tmds_d_n(tmds_d_n),
        .O_sdram_clk(O_sdram_clk), .O_sdram_cke(O_sdram_cke), .O_sdram_cs_n(O_sdram_cs_n), .O_sdram_cas_n(O_sdram_cas_n), .O_sdram_ras_n(O_sdram_ras_n), .O_sdram_wen_n(O_sdram_wen_n),
        .O_sdram_dqm(O_sdram_dqm), .O_sdram_addr(O_sdram_addr), .O_sdram_ba(O_sdram_ba), .IO_sdram_dq(dq),
        .sd_clk(sd_clk), .sd_mosi(sd_mosi), .sd_cs(sd_cs), .rs_tx(rs_tx), .uart_tx(uart_tx), .pa_en(pa_en), .hp_bck(hp_bck), .hp_ws(hp_ws), .hp_din(hp_din));
endmodule
