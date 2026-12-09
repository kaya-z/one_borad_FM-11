// sdram_tb_top_v0.1.sv  版: 0.1  作成: 2026-12-06  ライセンス: MIT  試験用の結合（sdram_ctrl + sdram_ports）
module sdram_tb_top #(parameter INIT_CLKS = 200)(
    input  wire clk, input wire rst_n,
    input  wire m_req, input wire m_we, input wire [19:0] m_addr, input wire [7:0] m_wdata, output wire m_ack, output wire [7:0] m_rdata,
    input  wire rq_req, input wire [14:0] rq_a, output wire rq_ack, output wire [7:0] rq_d,
    input  wire w_we, input wire [2:0] w_sel, input wire [17:0] w_addr, input wire [7:0] w_data, output wire w_overrun,
    output wire ready,
    output wire sd_cs_n, sd_ras_n, sd_cas_n, sd_we_n, output wire [1:0] sd_ba, output wire [10:0] sd_a, output wire [3:0] sd_dqm,
    output wire [31:0] sd_dq_o, output wire sd_dq_oe, input wire [31:0] sd_dq_i);
    wire c_req, c_we, c_ack; wire [22:0] c_addr; wire [7:0] c_wdata, c_rdata; wire sd_cke;
    sdram_ports p(.clk(clk), .rst_n(rst_n), .m_req(m_req), .m_we(m_we), .m_addr(m_addr), .m_wdata(m_wdata), .m_ack(m_ack), .m_rdata(m_rdata),
        .rq_req(rq_req), .rq_a(rq_a), .rq_ack(rq_ack), .rq_d(rq_d), .w_we(w_we), .w_sel(w_sel), .w_addr(w_addr), .w_data(w_data), .w_overrun(w_overrun),
        .c_req(c_req), .c_we(c_we), .c_addr(c_addr), .c_wdata(c_wdata), .c_ack(c_ack), .c_rdata(c_rdata), .c_ready(ready));
    sdram_ctrl #(.INIT_CLKS(INIT_CLKS)) c(.clk(clk), .rst_n(rst_n), .req(c_req), .we(c_we), .addr(c_addr), .wdata(c_wdata), .ack(c_ack), .rdata(c_rdata), .ready(ready),
        .sd_cke(sd_cke), .sd_cs_n(sd_cs_n), .sd_ras_n(sd_ras_n), .sd_cas_n(sd_cas_n), .sd_we_n(sd_we_n), .sd_ba(sd_ba), .sd_a(sd_a), .sd_dqm(sd_dqm),
        .sd_dq_o(sd_dq_o), .sd_dq_oe(sd_dq_oe), .sd_dq_i(sd_dq_i));
endmodule
