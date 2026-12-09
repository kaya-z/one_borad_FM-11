// fm11_storage_v0.2.v 版0.2（v0.1 から: blk_svc v0.2、dbg[15:0] = {blk st, blk busy, g, q_valid, a_hold, b_hold, op_busy, s_ready, 4'b0} を出力）
// fm11_storage_v0.1.v  版: 0.1  作成: 2026-12-06  ライセンス: MIT
// ストレージ部の結合: ローダ・レジスタ窓(ldr_regs) + 実行時 SD(sd_spi) + ブロック・サービス(blk_svc) + 2 クライアント調停。
//  - ローダ・モード（done=0）: SD ピンは ldr_regs の spi_raw が駆動。sd_spi はリセット保持。
//  - 実行時（done=1）: SD ピンは sd_spi が駆動。クライアント A = fm11_mdc（256 B セクタ要求、HD0 = ファイル 2）、
//    クライアント B = FDC（バイト位置 + 長さ + バッファ。FDC モデルは未実装でポートのみ）。
`timescale 1ns/1ps
module fm11_storage #(parameter DIV_INIT = 34, parameter DIV_FAST = 2)(
    input  wire clk, input wire rst_n,
    // ローダ用 CPU バス窓 $E0xx
    input  wire ld_sel, input wire ld_we, input wire ld_re, input wire [7:0] ld_addr, input wire [7:0] ld_din, output wire [7:0] ld_dout,
    output wire [2:0] win_sel, output wire win_we, output wire [17:0] win_addr, output wire [7:0] win_data,
    output wire [71:0] cfg_flat, output wire [7:0] fd0_type, fd1_type, hd_type, status, output wire done,
    // SD ピン
    output wire sck, output wire mosi, input wire miso, output wire cs_n,
    // クライアント A: fm11_mdc の sd_* / bb_* に接続
    input  wire a_sd_req, input wire a_sd_wr, input wire [31:0] a_sd_lba, output reg a_sd_done, output reg a_sd_err,
    output wire [7:0] a_bb_addr, output wire [7:0] a_bb_din, output wire a_bb_we, input wire [7:0] a_bb_dout,
    output wire a_media_ok, output wire [31:0] a_img_sectors,
    // クライアント B: FDC 用（req はレベルで done まで保持）
    input  wire b_req, input wire [1:0] b_file, input wire [31:0] b_off, input wire [10:0] b_len, input wire b_wr,
    output reg  b_done, output reg b_err,
    output wire [9:0] b_buf_addr, output wire [7:0] b_buf_wdata, output wire b_buf_we, input wire [7:0] b_buf_rdata,
    output wire sd_ready, output wire [15:0] dbg);

    wire r_sck, r_mosi, r_cs_n;
    wire [1:0] lk_file; wire [2:0] lk_idx; wire [31:0] lk_lba; wire [15:0] lk_ns; wire lk_valid;
    ldr_regs u_ldr(.clk(clk), .rst_n(rst_n), .sel(ld_sel), .we(ld_we), .re(ld_re), .addr(ld_addr), .din(ld_din), .dout(ld_dout),
        .sck(r_sck), .mosi(r_mosi), .miso(miso), .cs_n(r_cs_n),
        .win_we(win_we), .win_sel(win_sel), .win_addr(win_addr), .win_data(win_data),
        .lk_file(lk_file), .lk_idx(lk_idx), .lk_lba(lk_lba), .lk_ns(lk_ns), .lk_valid(lk_valid),
        .cfg_flat(cfg_flat), .fd0_type(fd0_type), .fd1_type(fd1_type), .hd_type(hd_type), .status(status), .done(done));

    wire s_sck, s_mosi, s_cs_n; wire s_init_err, s_sdhc;
    wire op_start, op_wr, op_busy, op_done, op_err, rd_valid, s_ready; wire [31:0] op_blk; wire [8:0] rd_idx, wr_idx; wire [7:0] rd_data, wr_data;
    sd_spi #(.DIV_INIT(DIV_INIT), .DIV_FAST(DIV_FAST)) u_sd(.clk(clk), .rst_n(rst_n & done), .sck(s_sck), .mosi(s_mosi), .miso(miso), .cs_n(s_cs_n),
        .ready(s_ready), .init_err(s_init_err), .sdhc(s_sdhc), .op_start(op_start), .op_wr(op_wr), .op_blk(op_blk), .op_busy(op_busy),
        .op_done(op_done), .op_err(op_err), .rd_valid(rd_valid), .rd_idx(rd_idx), .rd_data(rd_data), .wr_idx(wr_idx), .wr_data(wr_data));
    assign sck = done ? s_sck : r_sck; assign mosi = done ? s_mosi : r_mosi; assign cs_n = done ? s_cs_n : r_cs_n;
    assign sd_ready = s_ready;

    // ---- 調停 ----
    reg [1:0] g; reg a_hold, b_hold; wire [3:0] blk_dst;
    reg q_valid; reg [1:0] q_file; reg [31:0] q_off; reg [10:0] q_len; reg q_wr;
    wire blk_busy, blk_done, blk_err; wire [9:0] k_addr; wire k_we; wire [7:0] k_wdata; reg [7:0] k_rdata;
    blk_svc u_blk(.clk(clk), .rst_n(rst_n), .req_valid(q_valid), .req_file(q_file), .req_offset(q_off), .req_len(q_len), .req_wr(q_wr),
        .busy(blk_busy), .done(blk_done), .err(blk_err), .buf_addr(k_addr), .buf_we(k_we), .buf_wdata(k_wdata), .buf_rdata(k_rdata),
        .lk_file(lk_file), .lk_idx(lk_idx), .lk_lba(lk_lba), .lk_ns(lk_ns), .lk_valid(lk_valid),
        .op_start(op_start), .op_wr(op_wr), .op_blk(op_blk), .sd_ready(s_ready), .op_busy(op_busy), .op_done(op_done), .op_err(op_err),
        .rd_valid(rd_valid), .rd_idx(rd_idx), .rd_data(rd_data), .wr_idx(wr_idx), .wr_data(wr_data), .dbg_st(blk_dst));
    assign dbg = {blk_dst, blk_busy, g[0], q_valid, a_hold, b_hold, op_busy, s_ready, 4'b0};
    always @* k_rdata = (g == 2'd2) ? b_buf_rdata : a_bb_dout;
    assign a_bb_addr = k_addr[7:0]; assign a_bb_din = k_wdata; assign a_bb_we = k_we & (g == 2'd1);
    assign b_buf_addr = k_addr; assign b_buf_wdata = k_wdata; assign b_buf_we = k_we & (g == 2'd2);
    assign a_media_ok = s_ready & (hd_type != 8'd0);
    assign a_img_sectors = (hd_type == 8'h0C) ? 32'd80640 : 32'd0;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin g <= 0; a_hold <= 0; b_hold <= 0; q_valid <= 0; a_sd_done <= 0; a_sd_err <= 0; b_done <= 0; b_err <= 0;
            q_file <= 0; q_off <= 0; q_len <= 0; q_wr <= 0; end
        else begin
            q_valid <= 0;
            if (!a_sd_req) begin a_hold <= 0; a_sd_done <= 0; end
            if (!b_req) begin b_hold <= 0; b_done <= 0; end
            if (g == 0) begin
                if (!blk_busy && !q_valid && done) begin
                    if (a_sd_req && !a_hold) begin g <= 1; q_valid <= 1; q_file <= 2'd2; q_off <= {a_sd_lba[23:0], 8'd0}; q_len <= 11'd256; q_wr <= a_sd_wr; end
                    else if (b_req && !b_hold) begin g <= 2; q_valid <= 1; q_file <= b_file; q_off <= b_off; q_len <= b_len; q_wr <= b_wr; end
                end
            end else if (blk_done) begin
                if (g == 1) begin a_sd_done <= 1; a_sd_err <= blk_err; a_hold <= 1; end
                else begin b_done <= 1; b_err <= blk_err; b_hold <= 1; end
                g <= 0;
            end
        end
    end
endmodule
