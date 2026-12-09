// gfx_test_top_v0.1.sv  版: 0.1  作成: 2026-12-06  ライセンス: MIT  グラフィック試験用の結合: fm11_video v0.2 + sdram_ports v0.3 + sdram_ctrl v0.3（SDRAM ピンは TB のモデルへ）+ キャラクタ VRAM 配列
module gfx_test_top(
    input wire clk, input wire pclk, input wire rst_n,
    input wire [7:0] r1, r6, r10, r11, r12, r13, r14, r15, input wire e0b5,
    input wire [14:0] gvd_ad, input wire [7:0] gopt, input wire [31:0] pal, input wire [7:0] a0,
    input wire ank_we, input wire [11:0] ank_wa, input wire [7:0] ank_wd,
    output wire [9:0] tmds_b, tmds_g, tmds_r, output wire vid_hs, vid_vs, vid_de, output wire frame_start, output wire ready,
    output wire sd_cs_n, sd_ras_n, sd_cas_n, sd_we_n, output wire [1:0] sd_ba, output wire [10:0] sd_a, output wire [3:0] sd_dqm,
    output wire [31:0] sd_dq_o, output wire sd_dq_oe, input wire [31:0] sd_dq_i);
    wire v_req, v_ack, v_valid; wire [15:0] v_wa; wire [23:0] v_rd;
    wire c_req, c_we, c_ack, c_w32, c_burst, c_rvalid; wire [22:0] c_addr; wire [7:0] c_wdata, c_rdata; wire [3:0] c_be; wire [31:0] c_wdata32, c_rdata32; wire sd_cke;
    sdram_ports p(.clk(clk), .rst_n(rst_n), .m_req(1'b0), .m_we(1'b0), .m_addr(20'd0), .m_wdata(8'd0), .m_ack(), .m_rdata(),
        .rq_req(1'b0), .rq_a(15'd0), .rq_ack(), .rq_d(), .g_req(1'b0), .g_we(1'b0), .g_wa(16'd0), .g_be(3'd0), .g_wd(24'd0), .g_ack(), .g_rd(),
        .v_req(v_req), .v_wa(v_wa), .v_ack(v_ack), .v_valid(v_valid), .v_rd(v_rd), .c_rvalid(c_rvalid), .w_we(1'b0), .w_sel(3'd0), .w_addr(18'd0), .w_data(8'd0), .w_overrun(),
        .c_burst(c_burst), .c_req(c_req), .c_we(c_we), .c_addr(c_addr), .c_wdata(c_wdata), .c_w32(c_w32), .c_be(c_be), .c_wdata32(c_wdata32), .c_ack(c_ack), .c_rdata(c_rdata), .c_rdata32(c_rdata32), .c_ready(ready));
    sdram_ctrl #(.INIT_CLKS(200)) c(.clk(clk), .rst_n(rst_n), .req(c_req), .we(c_we), .addr(c_addr), .wdata(c_wdata), .burst(c_burst), .rvalid(c_rvalid), .w32(c_w32), .be(c_be), .wdata32(c_wdata32), .rdata32(c_rdata32), .ack(c_ack), .rdata(c_rdata), .ready(ready),
        .sd_cke(sd_cke), .sd_cs_n(sd_cs_n), .sd_ras_n(sd_ras_n), .sd_cas_n(sd_cas_n), .sd_we_n(sd_we_n), .sd_ba(sd_ba), .sd_a(sd_a), .sd_dqm(sd_dqm), .sd_dq_o(sd_dq_o), .sd_dq_oe(sd_dq_oe), .sd_dq_i(sd_dq_i));
    reg [7:0] cvc [0:2047]; reg [7:0] cva [0:2047]; wire [10:0] cv_a; reg [7:0] cv_code, cv_attr;
    always @(posedge pclk) begin cv_code <= cvc[cv_a]; cv_attr <= cva[cv_a]; end
    fm11_video video(.clk(clk), .pclk(pclk), .rst_n(rst_n), .ank_we(ank_we), .ank_wa(ank_wa), .ank_wd(ank_wd), .c_r1(r1), .c_r6(r6), .c_r10(r10), .c_r11(r11), .c_r12(r12), .c_r13(r13), .c_r14(r14), .c_r15(r15), .c_e0b5(e0b5),
        .gvd_ad(gvd_ad), .gopt(gopt), .pal(pal), .a0(a0), .v_req(v_req), .v_wa(v_wa), .v_ack(v_ack), .v_valid(v_valid), .v_rd(v_rd),
        .cv_a(cv_a), .cv_code(cv_code), .cv_attr(cv_attr), .tmds_b(tmds_b), .tmds_g(tmds_g), .tmds_r(tmds_r), .vid_hs(vid_hs), .vid_vs(vid_vs), .vid_de(vid_de), .frame_start(frame_start));
endmodule
