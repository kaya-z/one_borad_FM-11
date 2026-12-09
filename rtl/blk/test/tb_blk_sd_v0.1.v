// tb_blk_sd_v0.1.v  版: 0.1  作成: 2026-12-06  ライセンス: MIT
// blk_svc + 実 sd_spi.v + SPI カード・モデル（emulator/Fm11gtk/fpga/tb/tb_sd.v から流用）の結合試験。
// FILE0 = (lba 20, 8 ブロック) + (lba 60, 8 ブロック)。乱数で読み書きし、カード配列の内容と比較する。
`timescale 1ns/1ps
module tb_blk_sd;
    parameter DIVI = 8, DIVF = 2;
    reg clk = 0; always #5 clk = ~clk; reg rst_n = 0;
    reg req_valid = 0; reg [1:0] req_file = 0; reg [31:0] req_offset = 0; reg [10:0] req_len = 0; reg req_wr = 0;
    wire busy, done, err; wire [9:0] buf_addr; wire buf_we; wire [7:0] buf_wdata; reg [7:0] buf_rdata;
    wire [1:0] lk_file; wire [2:0] lk_idx; reg [31:0] lk_lba; reg [15:0] lk_ns; reg lk_valid;
    wire op_start, op_wr; wire [31:0] op_blk; wire op_busy, op_done, op_err, ready, init_err, sdhc;
    wire rd_valid; wire [8:0] rd_idx; wire [7:0] rd_data; wire [8:0] wr_idx; wire [7:0] wr_data;
    wire sck, mosi, cs_n, miso;
    blk_svc dut(.clk(clk), .rst_n(rst_n), .req_valid(req_valid), .req_file(req_file), .req_offset(req_offset), .req_len(req_len), .req_wr(req_wr),
        .busy(busy), .done(done), .err(err), .buf_addr(buf_addr), .buf_we(buf_we), .buf_wdata(buf_wdata), .buf_rdata(buf_rdata),
        .lk_file(lk_file), .lk_idx(lk_idx), .lk_lba(lk_lba), .lk_ns(lk_ns), .lk_valid(lk_valid),
        .op_start(op_start), .op_wr(op_wr), .op_blk(op_blk), .sd_ready(ready), .op_busy(op_busy), .op_done(op_done), .op_err(op_err),
        .rd_valid(rd_valid), .rd_idx(rd_idx), .rd_data(rd_data), .wr_idx(wr_idx), .wr_data(wr_data));
    sd_spi #(.DIV_INIT(DIVI), .DIV_FAST(DIVF)) sd(.clk(clk), .rst_n(rst_n), .sck(sck), .mosi(mosi), .miso(miso), .cs_n(cs_n),
        .ready(ready), .init_err(init_err), .sdhc(sdhc), .op_start(op_start), .op_wr(op_wr), .op_blk(op_blk), .op_busy(op_busy),
        .op_done(op_done), .op_err(op_err), .rd_valid(rd_valid), .rd_idx(rd_idx), .rd_data(rd_data), .wr_idx(wr_idx), .wr_data(wr_data));
    reg [7:0] xb [0:1023];
    always @(posedge clk) begin buf_rdata <= xb[buf_addr]; if (buf_we) xb[buf_addr] <= buf_wdata; end
    always @* begin
        lk_valid = 0; lk_lba = 0; lk_ns = 0;
        if (lk_file == 0 && lk_idx == 0) begin lk_valid = 1; lk_lba = 20; lk_ns = 8; end
        if (lk_file == 0 && lk_idx == 1) begin lk_valid = 1; lk_lba = 60; lk_ns = 8; end
    end
    function [31:0] maplba(input integer sec); maplba = (sec < 8) ? 20 + sec : 60 + sec - 8; endfunction

    // ---- カード・モデル（tb_sd.v と同じ。SDHC 固定）----
    reg [7:0] card [0:256*512-1]; reg [7:0] orig [0:256*512-1];
    integer NCR = 2;
    reg miso_r = 1; assign miso = cs_n ? 1'bz : miso_r;
    reg [7:0] rxs; integer nbits = 0; reg [7:0] obyte = 8'hFF; reg [7:0] rq [0:2047]; integer rq_rd = 0, rq_wr = 0;
    integer mst = 0, cb = 0; reg [5:0] cmdn; reg [31:0] carg; reg idle_state = 1, app_cmd = 0; integer acmd41_cnt = 0, waddr, wi, ii, rcount = 0, wcount = 0;
    task push; input [7:0] b; begin rq[rq_wr % 2048] = b; rq_wr = rq_wr + 1; end endtask
    task push_ncr; integer j; begin for (j = 0; j < NCR; j = j + 1) push(8'hFF); end endtask
    task exec_cmd; integer base, j; begin
        case (cmdn)
        0:  begin idle_state = 1; push_ncr; push(8'h01); end
        8:  begin push_ncr; push(8'h01); push(0); push(0); push(1); push(8'hAA); end
        55: begin push_ncr; push(idle_state ? 8'h01 : 8'h00); end
        41: begin push_ncr; if (!app_cmd) push(8'h05); else begin acmd41_cnt = acmd41_cnt + 1; if (acmd41_cnt < 4) push(8'h01); else begin idle_state = 0; push(8'h00); end end end
        58: begin push_ncr; push(8'h00); push(8'hC0); push(8'hFF); push(8'h80); push(8'h00); end
        16: begin push_ncr; push(8'h00); end
        17: begin push_ncr; push(8'h00); push(8'hFF); push(8'hFF); push(8'hFE); base = carg * 512; rcount = rcount + 1;
                  for (j = 0; j < 512; j = j + 1) push(card[base + j]); push(8'hAA); push(8'hBB); end
        24: begin push_ncr; push(8'h00); waddr = carg * 512; mst = 2; end
        default: begin push_ncr; push(8'h04); end
        endcase
        if (cmdn != 55) app_cmd = 0; else app_cmd = 1; end
    endtask
    task rx_byte; input [7:0] b; begin
        case (mst)
        0: if (b[7:6] == 2'b01) begin cmdn = b[5:0]; carg = 0; cb = 0; mst = 1; end
        1: begin if (cb < 4) carg = {carg[23:0], b}; cb = cb + 1; if (cb == 5) begin mst = 0; exec_cmd; end end
        2: if (b == 8'hFE) begin mst = 3; wi = 0; end
        3: begin card[waddr + wi] = b; wi = wi + 1; if (wi == 512) begin mst = 4; wi = 0; end end
        4: begin wi = wi + 1; if (wi == 2) begin push(8'h05); for (ii = 0; ii < 6; ii = ii + 1) push(8'h00); push(8'hFF); wcount = wcount + 1; mst = 0; end end
        endcase end
    endtask
    always @(negedge cs_n) begin nbits = 0; obyte = 8'hFF; miso_r = 1'b1; end
    always @(posedge sck) if (!cs_n) begin rxs = {rxs[6:0], mosi}; nbits = nbits + 1; if (nbits == 8) rx_byte(rxs); end
    always @(negedge sck) if (!cs_n) begin
        if (nbits == 8) begin nbits = 0; if (rq_rd < rq_wr) begin obyte = rq[rq_rd % 2048]; rq_rd = rq_rd + 1; end else obyte = 8'hFF; miso_r = obyte[7]; end
        else miso_r = obyte[7 - nbits];
    end

    // ---- 試験 ----
    reg [7:0] ref0 [0:16*512-1];
    task issue(input [1:0] file, input [31:0] off, input [10:0] len, input wr);
        begin @(posedge clk); #1; req_valid = 1; req_file = file; req_offset = off; req_len = len; req_wr = wr;
              @(posedge clk); #1; req_valid = 0; while (!done) @(posedge clk); end
    endtask
    integer it, nerr = 0, j, o, l, w, bb, kk, bad = 0; reg [7:0] v;
    initial begin
        for (ii = 0; ii < 256*512; ii = ii + 1) begin card[ii] = $random; orig[ii] = card[ii]; end
        for (ii = 0; ii < 16*512; ii = ii + 1) ref0[ii] = card[maplba(ii / 512)*512 + (ii % 512)];
        #100; rst_n = 1;
        // 準備前の要求は Not Ready
        issue(0, 0, 16, 0); if (!err) begin nerr = nerr + 1; $display("not-ready err missing"); end
        wait (ready || init_err); repeat (20) @(posedge clk);
        $display("card ready=%b init_err=%b sdhc=%b", ready, init_err, sdhc);
        for (it = 0; it < 150; it = it + 1) begin
            w = $random & 1; o = $unsigned($random) % (16*512); l = 1 + $unsigned($random) % 1024;
            if (($random & 7) == 0) begin l = 512; o = o & ~511; end
            if (o + l > 16*512) l = 16*512 - o;
            if (w) for (j = 0; j < l; j = j + 1) begin v = $random; xb[j] = v; ref0[o+j] = v; end
            issue(0, o, l, w);
            if (err) begin nerr = nerr + 1; $display("unexpected err it=%0d", it); end
            if (!w) for (j = 0; j < l; j = j + 1) if (xb[j] !== ref0[o+j]) begin nerr = nerr + 1; if (nerr < 8) $display("READ MISMATCH it=%0d o=%0d l=%0d j=%0d", it, o, l, j); j = l; end
        end
        for (ii = 0; ii < 16*512; ii = ii + 1) if (card[maplba(ii / 512)*512 + (ii % 512)] !== ref0[ii]) begin nerr = nerr + 1; if (bad++ < 3) $display("CARD MISMATCH at %0d", ii); end
        for (bb = 0; bb < 256; bb = bb + 1) if (!((bb >= 20 && bb < 28) || (bb >= 60 && bb < 68)))
            for (kk = 0; kk < 512; kk = kk + 1) if (card[bb*512+kk] !== orig[bb*512+kk]) begin nerr = nerr + 1; $display("COLLATERAL block %0d", bb); kk = 512; end
        issue(0, 16*512 - 8, 64, 0); if (!err) begin nerr = nerr + 1; $display("range err missing"); end
        $display("card reads=%0d writes=%0d errors=%0d %s", rcount, wcount, nerr, nerr ? "FAIL" : "PASS");
        $finish;
    end
    initial begin #900000000; $display("TIMEOUT FAIL"); $finish; end
endmodule
