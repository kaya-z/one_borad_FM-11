// tb_blk_v0.1.v  版: 0.1  作成: 2026-12-06  ライセンス: MIT
// blk_svc のランダム試験。ブロック・デバイス・モデル（sd_spi 互換のポート）、エクステント表（FILE0 = 2 エクステント）、基準配列と比較。
`timescale 1ns/1ps
module tb_blk;
    reg clk = 0, rst_n = 0; always #5 clk = ~clk;
    reg req_valid = 0; reg [1:0] req_file = 0; reg [31:0] req_offset = 0; reg [10:0] req_len = 0; reg req_wr = 0;
    wire busy, done, err; wire [9:0] buf_addr; wire buf_we; wire [7:0] buf_wdata; reg [7:0] buf_rdata;
    wire [1:0] lk_file; wire [2:0] lk_idx; reg [31:0] lk_lba; reg [15:0] lk_ns; reg lk_valid;
    wire op_start, op_wr; wire [31:0] op_blk; wire sd_ready = 1; reg op_busy = 0, op_done = 0, op_err = 0;
    reg rd_valid = 0; reg [8:0] rd_idx = 0; reg [7:0] rd_data = 0; wire [8:0] wr_idx; wire [7:0] wr_data;
    blk_svc dut(.*);
    // 外部バッファ（同期読み）
    reg [7:0] xb [0:1023];
    always @(posedge clk) begin buf_rdata <= xb[buf_addr]; if (buf_we) xb[buf_addr] <= buf_wdata; end
    // エクステント: FILE0 = (lba 10, 6 ブロック) + (lba 40, 10) = 16 ブロック。FILE1 = (100, 4)。FILE2 無し
    always @* begin
        lk_valid = 0; lk_lba = 0; lk_ns = 0;
        if (lk_file == 0 && lk_idx == 0) begin lk_valid = 1; lk_lba = 10; lk_ns = 6; end
        if (lk_file == 0 && lk_idx == 1) begin lk_valid = 1; lk_lba = 40; lk_ns = 10; end
        if (lk_file == 1 && lk_idx == 0) begin lk_valid = 1; lk_lba = 100; lk_ns = 4; end
    end
    function [31:0] maplba(input integer file, input integer sec);
        begin
            if (file == 0) maplba = (sec < 6) ? 10 + sec : (sec < 16) ? 40 + sec - 6 : 32'hFFFFFFFF;
            else if (file == 1) maplba = (sec < 4) ? 100 + sec : 32'hFFFFFFFF;
            else maplba = 32'hFFFFFFFF;
        end
    endfunction
    // ブロック・デバイス
    reg [7:0] dev [0:512*256-1]; integer reads = 0, writes = 0; integer bad_lba = -1;
    integer i;
    reg [31:0] cb; reg cw;
    initial begin
        forever begin
            @(posedge clk);
            if (op_start) begin
                cb = op_blk; cw = op_wr; op_busy <= 1; op_err <= 0;
                repeat (3) @(posedge clk);
                if (cb == bad_lba) begin op_busy <= 0; op_err <= 1; op_done <= 1; @(posedge clk); op_done <= 0; end
                else if (!cw) begin
                    for (i = 0; i < 512; i = i + 1) begin rd_valid <= 1; rd_idx <= i; rd_data <= dev[cb*512+i]; @(posedge clk); end
                    rd_valid <= 0; op_busy <= 0; op_done <= 1; @(posedge clk); op_done <= 0; reads = reads + 1;
                end else begin
                    // wr_idx を 0.. で出す。wr_data は 1 クロック後。実 sd_spi は idx を進めながら取り込む
                    for (i = 0; i < 512; i = i + 1) begin force_idx = i; @(posedge clk); @(posedge clk); dev[cb*512+i] = wr_data; end
                    force_idx = 0; op_busy <= 0; op_done <= 1; @(posedge clk); op_done <= 0; writes = writes + 1;
                end
            end
        end
    end
    integer force_idx = 0; assign wr_idx = force_idx[8:0];
    // 基準: 論理ファイル配列
    reg [7:0] ref0 [0:16*512-1]; reg [7:0] ref1 [0:4*512-1];
    reg [7:0] ex; reg [7:0] orig [0:512*256-1]; integer bb, kk; integer bad = 0;
    task issue(input [1:0] file, input [31:0] off, input [10:0] len, input wr);
        begin
            @(posedge clk); #1; req_valid = 1; req_file = file; req_offset = off; req_len = len; req_wr = wr;
            @(posedge clk); #1; req_valid = 0;
            while (!done) @(posedge clk);
        end
    endtask
    integer it, nerr = 0, j, o, l, fl, w, sec; reg [31:0] lb; reg [7:0] v;
    initial begin
        for (i = 0; i < 512*256; i = i + 1) dev[i] = $random;
        for (i = 0; i < 16*512; i = i + 1) begin sec = i / 512; ref0[i] = dev[maplba(0, sec)*512 + (i % 512)]; end
        for (i = 0; i < 4*512; i = i + 1) begin sec = i / 512; ref1[i] = dev[maplba(1, sec)*512 + (i % 512)]; end
        for (i = 0; i < 512*256; i = i + 1) orig[i] = dev[i];
        repeat (4) @(posedge clk); rst_n = 1;
        for (it = 0; it < 600; it = it + 1) begin
            fl = ($random & 3) == 0 ? 1 : 0; w = $random & 1;
            o = $unsigned($random) % ((fl ? 4 : 16) * 512); l = 1 + $unsigned($random) % 1024;
            if (($random & 7) == 0) l = (($random & 1) ? 512 : 256);
            if (($random & 7) == 0) o = o & ~511;
            if (o + l > (fl ? 4 : 16) * 512) l = (fl ? 4 : 16) * 512 - o;
            if (w) for (j = 0; j < l; j = j + 1) begin v = $random; xb[j] = v; if (fl) ref1[o+j] = v; else ref0[o+j] = v; end
            issue(fl, o, l, w);
            if (err) begin nerr = nerr + 1; $display("unexpected err it=%0d f=%0d o=%0d l=%0d w=%0d", it, fl, o, l, w); end
            if (!w) for (j = 0; j < l; j = j + 1) begin
                ex = fl ? ref1[o+j] : ref0[o+j];
                if (xb[j] !== ex) begin nerr = nerr + 1; if (nerr < 8) $display("READ MISMATCH it=%0d f=%0d o=%0d l=%0d j=%0d got %h exp %h", it, fl, o, l, j, xb[j], ex); j = l; end
            end
            // 書きは SD 側の実体で検証
            if (w) for (j = 0; j < l; j = j + 1) begin
                lb = maplba(fl, (o + j) / 512);
                if (dev[lb*512 + ((o + j) % 512)] !== (fl ? ref1[o+j] : ref0[o+j])) begin nerr = nerr + 1; if (nerr < 8) $display("WRITE MISMATCH it=%0d f=%0d o=%0d l=%0d j=%0d", it, fl, o, l, j); j = l; end
            end
        end
        // 範囲外・未割り当てファイル・デバイス・エラー
        issue(0, 16*512 - 100, 200, 0); if (!err) begin nerr = nerr + 1; $display("range err missing"); end
        issue(2, 0, 16, 0); if (!err) begin nerr = nerr + 1; $display("nofile err missing"); end
        bad_lba = 42; issue(0, 6*512 + 2*512, 16, 0); if (!err) begin nerr = nerr + 1; $display("sd err missing (read)"); end
        issue(0, 6*512 + 2*512, 512, 1); if (!err) begin nerr = nerr + 1; $display("sd err missing (write)"); end
        bad_lba = -1; issue(0, 6*512 + 2*512, 16, 0); if (err) begin nerr = nerr + 1; $display("err stuck"); end
        // 全体照合: FILE0/1 に割り当てたブロック以外が無傷であること
        for (bb = 0; bb < 256; bb = bb + 1) if (!((bb >= 10 && bb < 16) || (bb >= 40 && bb < 50) || (bb >= 100 && bb < 104)))
            for (kk = 0; kk < 512; kk = kk + 1) if (dev[bb*512+kk] !== orig[bb*512+kk]) begin nerr = nerr + 1; if (bad++ < 3) $display("COLLATERAL block %0d", bb); kk = 512; end
        $display("done: iterations=%0d device reads=%0d writes=%0d errors=%0d", it, reads, writes, nerr);
        $finish;
    end
    initial begin #400000000; $display("TIMEOUT"); $finish; end
endmodule
