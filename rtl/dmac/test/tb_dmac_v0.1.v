// tb_fdc_v0.1.v  版: 0.1  作成: 2026-12-06  ライセンス: MIT
// fdc_mb8877 + blk_svc + ブロック・デバイス・モデル。実イメージ（fb2hd00.img）を FD0（エクステント 2 個）として使い、コマンドごとに
// エミュレータ（Fm11FDCExec）と同じステータス/データになることを確認する。+IMG=fb2hd00.img。FAST=1（待ち時間なし）+ 実時間の測定 1 件。
`timescale 1ns/1ps
module tb_dmac #(parameter FAST = 1, parameter CPU = 64);
    reg clk = 0, rst_n = 0; always #5 clk = ~clk;
    reg we = 0, re = 0; reg [7:0] abus = 0; reg [7:0] din = 0; wire [7:0] dout_f, dout_d;
    wire fcs = (abus[7:3] == 5'b00110); wire dcs = (abus >= 8'h40 && abus <= 8'h57) || (abus >= 8'h94 && abus <= 8'h97);
    wire cs = fcs & (we | re); wire [2:0] addr = abus[2:0]; wire [7:0] dout = dout_f;
    wire dma_rd = dack_rd[1], dma_wr = dack_wr[1]; wire [7:0] dma_wdata = dev_wdata; wire drq, irq, irq6; wire [7:0] dma_dout; reg [1:0] drv_ok = 2'b01;
    wire [3:0] dack_rd, dack_wr; wire [7:0] dev_wdata; wire halt_req, irq2, dbusy; reg halt_ack = 0;
    wire m_req, m_we; wire [19:0] m_addr; wire [7:0] m_wdata; reg m_ack = 0; reg [7:0] m_rdata = 0;
    wire b_req, b_wr; wire [1:0] b_file; wire [31:0] b_off; wire [10:0] b_len; wire b_done, b_err;
    wire [9:0] k_addr; wire k_we; wire [7:0] k_wd, k_rd;
    fdc_mb8877 #(.CLKS_PER_US(CPU), .FAST(FAST)) fdc(.clk(clk), .rst_n(rst_n), .cs(cs), .we(we), .re(re), .addr(addr), .din(din), .dout(dout_f),
        .dma_rd(dma_rd), .dma_wr(dma_wr), .dma_wdata(dma_wdata), .dma_dout(dma_dout), .drq(drq), .irq(irq), .irq_fd2c6(irq6), .drv_ok_fd(drv_ok),
        .b_req(b_req), .b_file(b_file), .b_off(b_off), .b_len(b_len), .b_wr(b_wr), .b_done(b_done), .b_err(b_err),
        .b_buf_addr(k_addr), .b_buf_wdata(k_wd), .b_buf_we(k_we), .b_buf_rdata(k_rd));
    dmac #(.HOLD_CLKS(64)) dm(.clk(clk), .rst_n(rst_n), .cs(dcs & (we | re)), .we(we), .re(re), .addr(abus), .din(din), .dout(dout_d),
        .dreq({2'b00, drq, 1'b0}), .dack_rd(dack_rd), .dack_wr(dack_wr), .dev_rdata({16'd0, dma_dout, 8'd0}), .dev_wdata(dev_wdata),
        .halt_req(halt_req), .halt_ack(halt_ack), .m_req(m_req), .m_we(m_we), .m_addr(m_addr), .m_wdata(m_wdata), .m_ack(m_ack), .m_rdata(m_rdata),
        .irq2(irq2), .busy(dbusy));
    // HALT 応答（4 クロック遅れ）とメモリ（1 MB、3 クロック遅れ）
    reg [2:0] hq = 0; always @(posedge clk) begin hq <= {hq[1:0], halt_req}; halt_ack <= hq[2]; end
    reg [7:0] mem [0:1048575]; reg [1:0] mc = 0; integer halt_edges = 0; reg halt_prev = 0; integer bytes_moved = 0;
    always @(posedge clk) begin
        m_ack <= 0; halt_prev <= halt_req; if (halt_req && !halt_prev) halt_edges = halt_edges + 1;
        if (m_req && !m_ack) begin mc <= mc + 1; if (mc == 2) begin mc <= 0; m_ack <= 1; if (m_we) mem[m_addr] <= m_wdata; else m_rdata <= mem[m_addr]; bytes_moved = bytes_moved + 1; end end
    end
    // blk_svc（client B のみ）。fm11_storage を使うとカード・モデルが要るので、ここでは直結する
    reg q_valid = 0; reg [1:0] q_file; reg [31:0] q_off; reg [10:0] q_len; reg q_wr; reg hold = 0;
    wire blk_busy, blk_done, blk_err; reg b_done_r = 0, b_err_r = 0;
    assign b_done = b_done_r; assign b_err = b_err_r;
    always @(posedge clk) begin
        q_valid <= 0;
        if (b_req && !hold && !blk_busy && !q_valid) begin q_valid <= 1; q_file <= b_file; q_off <= b_off; q_len <= b_len; q_wr <= b_wr; hold <= 1; end
        if (blk_done) begin b_done_r <= 1; b_err_r <= blk_err; end
        if (!b_req) begin b_done_r <= 0; hold <= 0; end
    end
    wire [1:0] lk_file; wire [2:0] lk_idx; reg [31:0] lk_lba; reg [15:0] lk_ns; reg lk_valid;
    // FD0 = (lba 10, 1000 ブロック) + (lba 1500, 996 ブロック) = 1996 ブロック。FD1 無し
    always @* begin lk_valid = 0; lk_lba = 0; lk_ns = 0;
        if (lk_file == 0 && lk_idx == 0) begin lk_valid = 1; lk_lba = 10; lk_ns = 1000; end
        if (lk_file == 0 && lk_idx == 1) begin lk_valid = 1; lk_lba = 1500; lk_ns = 996; end end
    wire op_start, op_wr; wire [31:0] op_blk; reg op_busy = 0, op_done = 0, op_err = 0; reg rd_valid = 0; reg [8:0] rd_idx = 0; reg [7:0] rd_data = 0;
    wire [8:0] wr_idx; wire [7:0] wr_data; integer force_idx = 0; assign wr_idx = force_idx[8:0];
    blk_svc blk(.clk(clk), .rst_n(rst_n), .req_valid(q_valid), .req_file(q_file), .req_offset(q_off), .req_len(q_len), .req_wr(q_wr),
        .busy(blk_busy), .done(blk_done), .err(blk_err), .buf_addr(k_addr), .buf_we(k_we), .buf_wdata(k_wd), .buf_rdata(k_rd),
        .lk_file(lk_file), .lk_idx(lk_idx), .lk_lba(lk_lba), .lk_ns(lk_ns), .lk_valid(lk_valid),
        .op_start(op_start), .op_wr(op_wr), .op_blk(op_blk), .sd_ready(1'b1), .op_busy(op_busy), .op_done(op_done), .op_err(op_err),
        .rd_valid(rd_valid), .rd_idx(rd_idx), .rd_data(rd_data), .wr_idx(wr_idx), .wr_data(wr_data));
    reg [7:0] dev [0:512*3000-1]; reg [7:0] img [0:1021695]; integer i, cb; reg cw;
    initial forever begin @(posedge clk);
        if (op_start) begin cb = op_blk; cw = op_wr; op_busy <= 1; repeat (3) @(posedge clk);
            if (!cw) begin for (i = 0; i < 512; i = i + 1) begin rd_valid <= 1; rd_idx <= i; rd_data <= dev[cb*512+i]; @(posedge clk); end
                rd_valid <= 0; op_busy <= 0; op_done <= 1; @(posedge clk); op_done <= 0; end
            else begin for (i = 0; i < 512; i = i + 1) begin force_idx = i; @(posedge clk); @(posedge clk); dev[cb*512+i] = wr_data; end
                force_idx = 0; op_busy <= 0; op_done <= 1; @(posedge clk); op_done <= 0; end end end

    // ---- CPU ----
    task wrb(input [7:0] a, input [7:0] d); begin @(posedge clk); #1; abus = a; din = d; we = 1; @(posedge clk); #1; we = 0; end endtask
    task rdb(input [7:0] a, output [7:0] d); begin @(posedge clk); #1; abus = a; re = 1; #2; d = (dcs ? dout_d : dout_f); @(posedge clk); #1; re = 0; end endtask
    reg [7:0] v; integer errors = 0, checks = 0, k, ok;
    function integer pos(input integer t, input integer h, input integer s);
        pos = (t == 0) ? ((h == 0) ? (s - 1) * 128 : 3328 + (s - 1) * 256) : 9984 + ((t - 1) * 2 + h) * 6656 + (s - 1) * 256;
    endfunction
    task chk(input cond, input [255:0] msg); begin checks = checks + 1; if (!cond) begin errors = errors + 1; $display("FAIL: %0s", msg); end end endtask
    // 割り込みフラグ ($FD37 bit6) を待つ（ブート ROM と同じ）
    task wait_irq; integer t; begin t = 0; rdb(8'h37, v); while (!v[6] && t < 6000000) begin repeat (FAST ? 1 : 50) @(posedge clk); rdb(8'h37, v); t = t + 1; end end endtask
    task dma_set(input [1:0] ch, input [3:0] bk, input [15:0] ad, input [15:0] cnt, input [7:0] mode);
        begin wrb(8'h40 + ch * 4, ad[15:8]); wrb(8'h41 + ch * 4, ad[7:0]); wrb(8'h42 + ch * 4, cnt[15:8]); wrb(8'h43 + ch * 4, cnt[7:0]); wrb(8'h50 + ch, mode); wrb(8'h94 + ch, {4'd0, bk}); end
    endtask
    function [15:0] cnt_of(input integer dummy); cnt_of = 0; endfunction
    reg [7:0] hi, lo;
    initial begin
        i = $fopen(`IMGFILE, "rb"); k = $fread(img, i); $fclose(i);
        for (k = 0; k < 512*3000; k = k + 1) dev[k] = 8'hEE;
        for (k = 0; k < 1021696; k = k + 1) begin if (k < 1000*512) dev[10*512 + k] = img[k]; else dev[1500*512 + k - 1000*512] = img[k]; end
        for (k = 0; k < 1048576; k = k + 1) mem[k] = 8'h00;
        #100; rst_n = 1; repeat (4) @(posedge clk);
        // レジスタ読み書き
        wrb(8'h40, 8'h12); wrb(8'h41, 8'h34); rdb(8'h40, v); chk(v == 8'h12, "addr hi"); rdb(8'h41, v); chk(v == 8'h34, "addr lo"); wrb(8'h98 - 8'h4 + 8'h0, 8'h00);
        wrb(8'h95, 8'h0F); rdb(8'h95, v); chk(v == 8'h0F, "bank");
        $display("stage 1 t=%0t", $time); // 1. ブート ROM と同じ手順: ch1、T/H=1、IO→メモリ、カウント $0400 で、T0H0 セクタ 1（128 B）を $0400 へ
        wrb(8'h31, 8'd0); wrb(8'h30, 8'h03); wait_irq; wrb(8'h34, 8'h00); wrb(8'h32, 8'd1);
        dma_set(1, 4'd0, 16'h0400, 16'h0400, 8'h04); wrb(8'h54, 8'h03); wrb(8'h55, 8'h00); wrb(8'h56, 8'h08);
        wrb(8'h30, 8'h80); wait_irq; repeat (200) @(posedge clk);
        rdb(8'h42 + 4, hi); rdb(8'h43 + 4, lo); chk({hi, lo} == 16'd896, "boot: residual count 896");
        rdb(8'h40 + 4, hi); rdb(8'h41 + 4, lo); chk({hi, lo} == 16'h0480, "boot: address advanced to $0480");
        ok = 1; for (k = 0; k < 128; k = k + 1) if (mem[16'h0400 + k] !== img[pos(0, 0, 1) + k]) ok = 0; chk(ok, "boot: IPL data in memory");
        chk(mem[16'h0480] === 8'h00, "boot: nothing beyond 128 bytes"); rdb(8'h51, v); chk(v[6] && !v[7], "boot: B/R set, DE clear (count not exhausted)");
        $display("stage 2 t=%0t", $time); // 2. 完了 + 割り込み: ch1 を MFM 256 B、カウント 256、$FD55 bit1 = 1、バンク 3、アドレス $1000
        wrb(8'h34, 8'h41); wrb(8'h32, 8'd1); dma_set(1, 4'd3, 16'h1000, 16'd256, 8'h04); wrb(8'h55, 8'h02); wrb(8'h30, 8'h90 - 8'h10); wait_irq; repeat (200) @(posedge clk);
        ok = 1; for (k = 0; k < 256; k = k + 1) if (mem[20'h31000 + k] !== img[pos(0, 1, 1) + k]) ok = 0; chk(ok, "MFM sector to bank 3");
        chk(irq2 == 1, "irq2 raised at count 0"); rdb(8'h55, v); chk(v[7], "$FD55 bit7"); rdb(8'h51, v); chk(v[7], "DE set"); chk(irq2 == 0, "irq2 cleared by reading control"); rdb(8'h51, v); chk(!v[7], "DE cleared by the read");
        $display("stage 3 t=%0t", $time); // 3. アドレス減算モード（bit3）と複数セクタ: 2 セクタ（512 B）を $2000 から下向きに
        wrb(8'h55, 8'h00); wrb(8'h32, 8'd1); wrb(8'h34, 8'h41); wrb(8'h33, 8'd1); wrb(8'h30, 8'h13); wait_irq;
        dma_set(1, 4'd0, 16'h21FF, 16'd512, 8'h0C); wrb(8'h30, 8'h90); wait_irq; repeat (200) @(posedge clk);
        ok = 1; for (k = 0; k < 512; k = k + 1) if (mem[16'h21FF - k] !== img[pos(1, 1, 1) + k]) ok = 0; chk(ok, "decrement mode, 2 sectors");   // トラック 1 面 1 セクタ 1〜2 は連続
        $display("stage 4 t=%0t", $time); // 4. メモリ→IO（書き込み）: $3000 の 256 B をトラック 5 面 0 セクタ 9 へ（T/H=1）
        for (k = 0; k < 256; k = k + 1) mem[16'h3000 + k] = k ^ 8'h5C;
        wrb(8'h31, 8'd5); wrb(8'h34, 8'h40); wrb(8'h32, 8'd9); dma_set(1, 4'd0, 16'h3000, 16'd256, 8'h05); wrb(8'h30, 8'hA0); wait_irq; repeat (200) @(posedge clk);
        ok = 1; for (k = 0; k < 256; k = k + 1) begin
            if (pos(5, 0, 9) + k < 1000*512) begin if (dev[10*512 + pos(5, 0, 9) + k] !== (k ^ 8'h5C)) ok = 0; end
            else if (dev[1500*512 + pos(5, 0, 9) + k - 1000*512] !== (k ^ 8'h5C)) ok = 0; end chk(ok, "memory -> disk via DMA");
        $display("stage 5 t=%0t", $time); // 5. サイクルスチール（T/H=0）: HALT が 1 バイトごとに出入りする
        halt_edges = 0; wrb(8'h32, 8'd9); dma_set(1, 4'd0, 16'h4000, 16'd256, 8'h00); wrb(8'h30, 8'h80); wait_irq; repeat (200) @(posedge clk);
        ok = 1; for (k = 0; k < 256; k = k + 1) if (mem[16'h4000 + k] !== (k ^ 8'h5C)) ok = 0; chk(ok, "cycle steal read-back");
        chk(FAST || halt_edges >= 200, "T/H=0: HALT asserted per byte"); $display("halt edges (T/H=0, 256 bytes) = %0d", halt_edges);
        $display("stage 6 t=%0t", $time); // 6. バースト（T/H=1）: HALT は 1 回で済む（FAST のとき）
        halt_edges = 0; wrb(8'h32, 8'd9); dma_set(1, 4'd0, 16'h5000, 16'd256, 8'h04); wrb(8'h30, 8'h80); wait_irq; repeat (200) @(posedge clk);
        $display("halt edges (T/H=1, 256 bytes) = %0d", halt_edges); chk(halt_edges <= 4, "T/H=1: burst keeps HALT");
        $display("stage 7 t=%0t", $time); // 7. カウント 0 のチャネルは転送しない
        dma_set(1, 4'd0, 16'h6000, 16'd0, 8'h04); wrb(8'h32, 8'd9); wrb(8'h30, 8'h80); wait_irq; repeat (200) @(posedge clk); chk(mem[16'h6000] === 8'h00, "count 0: no transfer");
        $display("dmac: checks=%0d errors=%0d %s", checks, errors, errors ? "FAIL" : "PASS");
        $finish;
    end
    initial begin #20000000000; $display("TIMEOUT FAIL"); $finish; end
endmodule
