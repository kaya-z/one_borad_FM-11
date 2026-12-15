// tb_fdc_v0.3.v  版: 0.3（v0.2 から: fdc_mb8877 v0.6 の「ステータスの読み出しで IRQ を消し、$FD37 の読み出しでは消さない」を確認する 3 件を追加。作成: 2026-12-13）
// tb_fdc_v0.2.v  版: 0.2（v0.1 から: fdc_mb8877 v0.5（FAST が入力ポート）に対応。作成: 2026-12-13）
// tb_fdc_v0.1.v  版: 0.1  作成: 2026-12-06  ライセンス: MIT
// fdc_mb8877 + blk_svc + ブロック・デバイス・モデル。実イメージ（fb2hd00.img）を FD0（エクステント 2 個）として使い、コマンドごとに
// エミュレータ（Fm11FDCExec）と同じステータス/データになることを確認する。+IMG=fb2hd00.img。FAST=1（待ち時間なし）+ 実時間の測定 1 件。
`timescale 1ns/1ps
module tb_fdc #(parameter FAST = 1, parameter CPU = 64);
    reg clk = 0, rst_n = 0; always #5 clk = ~clk;
    reg cs = 0, we = 0, re = 0; reg [2:0] addr = 0; reg [7:0] din = 0; wire [7:0] dout;
    reg dma_rd = 0, dma_wr = 0; reg [7:0] dma_wdata = 0; wire drq, irq, irq6; wire [7:0] dma_dout; reg [1:0] drv_ok = 2'b01;
    wire b_req, b_wr; wire [1:0] b_file; wire [31:0] b_off; wire [10:0] b_len; wire b_done, b_err;
    wire [9:0] k_addr; wire k_we; wire [7:0] k_wd, k_rd;
    reg fast_r = FAST;   // v0.2: FAST は fdc_mb8877 v0.5 の入力ポート
    fdc_mb8877 #(.CLKS_PER_US(CPU)) fdc(.clk(clk), .rst_n(rst_n), .FAST(fast_r), .cs(cs), .we(we), .re(re), .addr(addr), .din(din), .dout(dout),
        .dma_rd(dma_rd), .dma_wr(dma_wr), .dma_wdata(dma_wdata), .dma_dout(dma_dout), .drq(drq), .irq(irq), .irq_fd2c6(irq6), .drv_ok_fd(drv_ok),
        .b_req(b_req), .b_file(b_file), .b_off(b_off), .b_len(b_len), .b_wr(b_wr), .b_done(b_done), .b_err(b_err),
        .b_buf_addr(k_addr), .b_buf_wdata(k_wd), .b_buf_we(k_we), .b_buf_rdata(k_rd));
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
    task wr(input [2:0] a, input [7:0] d); begin @(posedge clk); #1; cs = 1; we = 1; addr = a; din = d; @(posedge clk); #1; cs = 0; we = 0; end endtask
    task rdr(input [2:0] a, output [7:0] d); begin @(posedge clk); #1; cs = 1; re = 1; addr = a; #2; d = dout; @(posedge clk); #1; cs = 0; re = 0; end endtask
    reg [7:0] v; integer errors = 0, checks = 0;
    function integer pos(input integer t, input integer h, input integer s);
        pos = (t == 0) ? ((h == 0) ? (s - 1) * 128 : 3328 + (s - 1) * 256) : 9984 + ((t - 1) * 2 + h) * 6656 + (s - 1) * 256;
    endfunction
    task chk(input cond, input [255:0] msg); begin checks = checks + 1; if (!cond) begin errors = errors + 1; $display("FAIL: %0s", msg); end end endtask
    task wait_done; integer t; begin t = 0; rdr(0, v); while (v[0] && t < 4000000) begin if (!FAST) repeat (100) @(posedge clk); rdr(0, v); t = t + 1; end end endtask
    // コマンド実行。データ転送は CPU ポーリング（T/H = 0 相当）: DRQ が立つたびに $FD33 を読む/書く
    reg [7:0] rbuf [0:1023]; integer nr; reg [7:0] wbuf [0:1023]; integer nw; reg dowrite;
    task run(input [7:0] cmd, input write_data);
        integer t; begin
            nr = 0; nw = 0; wr(0, cmd); t = 0; rdr(0, v);
            while (v[0] && t < 8000000) begin
                if (!FAST) repeat (20) @(posedge clk);
                if (v[1]) begin if (write_data) begin wr(3, wbuf[nw]); nw = nw + 1; end else begin rdr(3, rbuf[nr]); nr = nr + 1; end end
                rdr(0, v); t = t + 1; end
        end
    endtask
    integer k, ok, t0;
    initial begin
        i = $fopen(`IMGFILE, "rb"); k = $fread(img, i); $fclose(i);
        for (k = 0; k < 512*3000; k = k + 1) dev[k] = 8'hEE;
        for (k = 0; k < 1021696; k = k + 1) begin if (k < 1000*512) dev[10*512 + k] = img[k]; else dev[1500*512 + k - 1000*512] = img[k]; end
        #100; rst_n = 1; repeat (4) @(posedge clk);
        // 1. 存在検査（ブート ROM）: FORCE INTERRUPT → 補数を書いて読み返す
        wr(0, 8'hD0); rdr(0, v); chk(v[0] == 0, "busy clear after D0"); wr(3, 8'h5A); rdr(3, v); chk(v == 8'h5A, "data reg write/read");
        // 2. RESTORE: 準備完了、トラック 0
        // v0.3: MB8877 の INTRQ はステータスの読み出しで消える。完了は IRQ ピンで待ち、$FD37 では消えず、ステータスで消えることを見る
        wr(1, 8'd40); wr(0, 8'h03); begin : wi integer t; t = 0; while (!irq && t < 4000000) begin @(posedge clk); t = t + 1; end end
        rdr(7, v); chk(v[6] && irq, "irq flag after restore ($FD37 bit6)"); rdr(7, v); chk(v[6] && irq, "irq kept after the $FD37 read (v0.6)");
        rdr(0, v); chk(v == 8'h00, "restore status 0"); rdr(7, v); chk(!v[6] && !irq, "irq cleared by the status read (v0.6)"); rdr(1, v); chk(v == 0, "restore track 0");
        wr(0, 8'h03); begin : wj integer t; t = 0; while (!irq && t < 4000000) begin @(posedge clk); t = t + 1; end end chk(irq, "irq set again by the next command"); rdr(0, v);
        // 3. ブート: トラック 0 面 0 セクタ 1 を FM（密度 0）で読む → 128 バイト
        wr(4, 8'h00); wr(2, 8'd1); run(8'h80, 0);
        rdr(0, v); chk(v == 8'h00, "read S1 status"); chk(nr == 128, "S1 is 128 bytes"); ok = 1; for (k = 0; k < 128; k = k + 1) if (rbuf[k] !== img[pos(0, 0, 1) + k]) ok = 0; chk(ok, "S1 data = image");
        // 4. 密度 0 でトラック 0 面 1（256 B/セクタ）→ Record Not Found
        wr(4, 8'h01); wr(2, 8'd1); run(8'h80, 0); rdr(0, v); chk(v == 8'h10, "MFM sector with density 0 -> RNF");
        // 5. 密度 1（MFM）で同じ
        wr(4, 8'h41); wr(2, 8'd1); run(8'h80, 0); rdr(0, v); chk(v == 8'h00 && nr == 256, "T0H1 S1 MFM ok");
        ok = 1; for (k = 0; k < 256; k = k + 1) if (rbuf[k] !== img[pos(0, 1, 1) + k]) ok = 0; chk(ok, "T0H1 data");
        // 6. SEEK してトラック 33 面 1 セクタ 26、複数セクタ（m=1）で 27 番を要求して終わる
        wr(3, 8'd33); wr(0, 8'h13); wait_done; rdr(1, v); chk(v == 8'd33, "seek 33"); wr(4, 8'h41); wr(2, 8'd25); run(8'h90, 0);
        rdr(0, v); chk(v == 8'h00 && nr == 512, "multi sector: 25,26 then end"); rdr(2, v); chk(v == 8'd27, "sector reg = 27 after multi");
        ok = 1; for (k = 0; k < 256; k = k + 1) if (rbuf[k] !== img[pos(33, 1, 25) + k] || rbuf[256 + k] !== img[pos(33, 1, 26) + k]) ok = 0; chk(ok, "multi sector data");
        // 7. 書き込みと読み戻し（トラック 5 面 0 セクタ 9）
        wr(3, 8'd5); wr(0, 8'h13); wait_done; wr(4, 8'h40); wr(2, 8'd9); for (k = 0; k < 256; k = k + 1) wbuf[k] = k ^ 8'hA5; run(8'hA0, 1);
        rdr(0, v); chk(v == 8'h00 && nw == 256, "write status"); wr(2, 8'd9); run(8'h80, 0); ok = 1; for (k = 0; k < 256; k = k + 1) if (rbuf[k] !== wbuf[k]) ok = 0; chk(ok, "write read back");
        ok = 1; for (k = 0; k < 256; k = k + 1) begin
            // デバイス上の位置（FD0 のエクステント 2 個）
            if (pos(5, 0, 9) + k < 1000*512) begin if (dev[10*512 + pos(5, 0, 9) + k] !== wbuf[k]) ok = 0; end
            else if (dev[1500*512 + pos(5, 0, 9) + k - 1000*512] !== wbuf[k]) ok = 0; end chk(ok, "device updated");
        wr(2, 8'd8); run(8'h80, 0); ok = 1; for (k = 0; k < 256; k = k + 1) if (rbuf[k] !== img[pos(5, 0, 8) + k]) ok = 0; chk(ok, "neighbour sector untouched");
        // 8. エクステント境界をまたぐ位置（バイト 512000 付近）のセクタを読む: 面 0 トラック 74 付近
        wr(3, 8'd40); wr(0, 8'h13); wait_done; wr(4, 8'h40); wr(2, 8'd1); run(8'h80, 0); ok = 1; for (k = 0; k < 256; k = k + 1) if (rbuf[k] !== img[pos(40, 0, 1) + k]) ok = 0; chk(ok, "T40 read");
        // 9. エラー: ドライブ無し（ドライブ 2）→ Not Ready、ベリファイ付き SEEK が範囲外 → Seek Error
        wr(5, 8'd2); wr(2, 8'd1); run(8'h80, 0); rdr(0, v); chk(v == 8'h80, "no drive -> Not Ready"); wr(5, 8'd0);
        wr(3, 8'd90); wr(0, 8'h17); wait_done; rdr(0, v); chk(v == 8'h10, "verify seek out of range -> Seek Error");
        wr(3, 8'd10); wr(0, 8'h13); wait_done; wr(2, 8'd30); run(8'h80, 0); rdr(0, v); chk(v == 8'h10, "sector 30 -> RNF");
        // 10. READ ADDRESS（6 バイト）、READ TRACK、WRITE TRACK
        wr(4, 8'h41); run(8'hC0, 0); rdr(0, v); chk(v == 8'h00 && nr == 6 && rbuf[0] == 8'd10 && rbuf[1] == 8'd1 && rbuf[3] == 8'd1, "read address");
        run(8'hE0, 0); rdr(0, v); chk(v == 8'h10, "read track -> RNF"); run(8'hF0, 0); rdr(0, v); chk(v == 8'h20, "write track -> Write Error");
        // 11. STEP 系（ベリファイなし）: STEP-IN でトラック +1、STEP-OUT で -1
        wr(1, 8'd20); wr(0, 8'h43); wait_done; rdr(1, v); chk(v == 8'd21, "step in"); wr(0, 8'h63); wait_done; rdr(1, v); chk(v == 8'd20, "step out");
        // 12. DMAC 経路: dma_rd ストローブで読む
        wr(4, 8'h40); wr(3, 8'd2); wr(0, 8'h13); wait_done; wr(2, 8'd3); wr(0, 8'h80); k = 0;
        begin : dmal integer tt; tt = 0; while (tt < 3000000) begin @(posedge clk); tt = tt + 1; if (drq) begin #1 dma_rd = 1; rbuf[k] = dma_dout; k = k + 1; @(posedge clk); #1 dma_rd = 0; end if (!fdc.status[0] && tt > 100 && !drq) tt = 3000000; end end
        ok = (k == 256); for (i = 0; i < 256; i = i + 1) if (rbuf[i] !== img[pos(2, 0, 3) + i]) ok = 0; if (!ok) $display("dma k=%0d first %h exp %h", k, rbuf[0], img[pos(2,0,3)]); chk(ok, "dma strobe read");
        // 13. v0.2: 実行時の切り替え。同じ READ SECTOR を fast_r = 1 と 0 で行い、かかった時間を比べる（1 は待ちなし、0 は実機相当 = 数十 ms 以上）
        begin : swt realtime ta, tf, ts; integer tt;
            fast_r = 1; wr(4, 8'h40); wr(3, 8'd4); wr(0, 8'h13); wait_done; wr(2, 8'd2); ta = $realtime; wr(0, 8'h80); tt = 0; rdr(0, v);
            while (v[0] && tt < 400000) begin if (v[1]) rdr(3, v); rdr(0, v); tt = tt + 1; end tf = $realtime - ta;
            fast_r = 0; wr(3, 8'd6); wr(0, 8'h13); tt = 0; rdr(0, v); while (v[0] && tt < 4000000) begin repeat (200) @(posedge clk); rdr(0, v); tt = tt + 1; end
            wr(2, 8'd2); ta = $realtime; wr(0, 8'h80); tt = 0; rdr(0, v);
            while (v[0] && tt < 4000000) begin if (v[1]) rdr(3, v); else repeat (50) @(posedge clk); rdr(0, v); tt = tt + 1; end ts = $realtime - ta;
            $display("READ SECTOR: FAST=1 %0.0f ns, FAST=0 %0.0f ns", tf, ts);
            chk(tf < 1000000.0, "FAST=1: under 1 ms"); chk(ts > 5000000.0, "FAST=0: over 5 ms (real-time wait)");
        end
        $display("fdc: checks=%0d errors=%0d %s", checks, errors, errors ? "FAIL" : "PASS");
        $finish;
    end
    initial begin repeat (2000) #10000000; $display("TIMEOUT FAIL"); $finish; end
endmodule
