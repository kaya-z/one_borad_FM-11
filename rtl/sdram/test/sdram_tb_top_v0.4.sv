// sdram_tb_top_v0.4.sv  版: 0.4（v0.3 から: sdram_ports v0.5 以降の Z80 ポート z_* を 0 に結ぶ（v0.3 は未接続）。作成: 2026-12-15）
// sdram_tb_top_v0.3.sv  版: 0.3（v0.2 から: 映像バースト v_valid、ctrl の burst/rvalid）
// sdram_tb_top_v0.2.sv  版: 0.2（v0.1 から: g_*/v_* ポートと 32 ビット・アクセス）
// sdram_tb_top_v0.1.sv  版: 0.1  作成: 2026-12-06  ライセンス: MIT  試験用の結合（sdram_ctrl + sdram_ports）
module sdram_tb_top #(parameter INIT_CLKS = 200)(
    input  wire clk, input wire rst_n,
    input  wire m_req, input wire m_we, input wire [19:0] m_addr, input wire [7:0] m_wdata, output wire m_ack, output wire [7:0] m_rdata,
    input  wire rq_req, input wire [14:0] rq_a, output wire rq_ack, output wire [7:0] rq_d,
    input  wire g_req, input wire g_we, input wire [15:0] g_wa, input wire [2:0] g_be, input wire [23:0] g_wd, output wire g_ack, output wire [23:0] g_rd,
    input  wire v_req, input wire [15:0] v_wa, output wire v_ack, output wire v_valid, output wire [23:0] v_rd,
    input  wire w_we, input wire [2:0] w_sel, input wire [17:0] w_addr, input wire [7:0] w_data, output wire w_overrun,
    output wire ready,
    output wire sd_cs_n, sd_ras_n, sd_cas_n, sd_we_n, output wire [1:0] sd_ba, output wire [10:0] sd_a, output wire [3:0] sd_dqm,
    output wire [31:0] sd_dq_o, output wire sd_dq_oe, input wire [31:0] sd_dq_i);
    wire c_burst, c_rvalid; wire c_req, c_we, c_ack, c_w32; wire [22:0] c_addr; wire [7:0] c_wdata, c_rdata; wire [3:0] c_be; wire [31:0] c_wdata32, c_rdata32; wire sd_cke;
    sdram_ports p(.clk(clk), .rst_n(rst_n), .m_req(m_req), .m_we(m_we), .m_addr(m_addr), .m_wdata(m_wdata), .m_ack(m_ack), .m_rdata(m_rdata),
        .rq_req(rq_req), .rq_a(rq_a), .rq_ack(rq_ack), .rq_d(rq_d), .g_req(g_req), .g_we(g_we), .g_wa(g_wa), .g_be(g_be), .g_wd(g_wd), .g_ack(g_ack), .g_rd(g_rd), .v_req(v_req), .v_wa(v_wa), .v_ack(v_ack), .v_valid(v_valid), .v_rd(v_rd), .c_rvalid(c_rvalid), .z_req(1'b0), .z_we(1'b0), .z_a(16'd0), .z_wd(8'd0), .z_ack(), .z_rd(), .c_burst(c_burst), .w_we(w_we), .w_sel(w_sel), .w_addr(w_addr), .w_data(w_data), .w_overrun(w_overrun),
        .c_req(c_req), .c_we(c_we), .c_addr(c_addr), .c_wdata(c_wdata), .c_w32(c_w32), .c_be(c_be), .c_wdata32(c_wdata32), .c_ack(c_ack), .c_rdata(c_rdata), .c_rdata32(c_rdata32), .c_ready(ready));
    sdram_ctrl #(.INIT_CLKS(INIT_CLKS)) c(.clk(clk), .rst_n(rst_n), .req(c_req), .burst(c_burst), .rvalid(c_rvalid), .we(c_we), .addr(c_addr), .wdata(c_wdata), .w32(c_w32), .be(c_be), .wdata32(c_wdata32), .rdata32(c_rdata32), .ack(c_ack), .rdata(c_rdata), .ready(ready),
        .sd_cke(sd_cke), .sd_cs_n(sd_cs_n), .sd_ras_n(sd_ras_n), .sd_cas_n(sd_cas_n), .sd_we_n(sd_we_n), .sd_ba(sd_ba), .sd_a(sd_a), .sd_dqm(sd_dqm),
        .sd_dq_o(sd_dq_o), .sd_dq_oe(sd_dq_oe), .sd_dq_i(sd_dq_i));
endmodule
