// tb_ldr_v0.1.v  版: 0.1  作成: 2026-12-06  ライセンス: MIT
// ldr_regs の再生試験。C++ ハーネス(loader_tb)が記録した I/O アクセス・ログを再生し、SD カード(ビット単位モデル)と
// 窓/エクステント/設定の結果を C++ の出力と比較できる形でダンプする。
// +IMG=sd.img +LOG=io.log +OUT=outdir
`timescale 1ns/1ps
module tb_ldr;
    reg clk = 0, rst_n = 0; always #5 clk = ~clk;
    reg sel = 0, we = 0, re = 0; reg [7:0] addr = 0, din = 0; wire [7:0] dout;
    wire sck, mosi, cs_n; reg miso = 1;
    wire win_we; wire [2:0] win_sel; wire [17:0] win_addr; wire [7:0] win_data;
    wire [71:0] cfg_flat; wire [7:0] t0, t1, t2, status; wire done;
    reg [1:0] lkf = 0; reg [2:0] lki = 0; wire [31:0] lkl; wire [15:0] lkn; wire lkv;
    ldr_regs dut(.clk(clk), .rst_n(rst_n), .sel(sel), .we(we), .re(re), .addr(addr), .din(din), .dout(dout),
        .sck(sck), .mosi(mosi), .miso(miso), .cs_n(cs_n), .win_we(win_we), .win_sel(win_sel), .win_addr(win_addr), .win_data(win_data),
        .lk_file(lkf), .lk_idx(lki), .lk_lba(lkl), .lk_ns(lkn), .lk_valid(lkv),
        .cfg_flat(cfg_flat), .fd0_type(t0), .fd1_type(t1), .hd_type(t2), .status(status), .done(done));

    // ---- SD カード・モデル ----
    reg [7:0] img [0:4*1024*1024-1]; integer imgsz;
    reg [7:0] q [0:1023]; integer qh = 0, qt = 0;
    reg [7:0] cmd [0:5]; integer cmdn = 0; integer acmd_cnt = 0; reg app = 0;
    reg [7:0] rxs, txs; integer nb = 0; reg cs_prev = 1;
    task push(input [7:0] b); begin q[qt % 1024] = b; qt = qt + 1; end endtask
    task docmd; integer c, i; reg [31:0] arg; reg wasapp;
        begin
            c = cmd[0] & 63; arg = {cmd[1], cmd[2], cmd[3], cmd[4]};
            qh = 0; qt = 0; push(8'hFF); wasapp = app; app = 0;
            if (c == 0) push(1);
            else if (c == 8) begin push(1); push(0); push(0); push(1); push(8'hAA); end
            else if (c == 55) begin push(acmd_cnt >= 3 ? 0 : 1); app = 1; end
            else if (c == 41 && wasapp) begin
                if (!arg[30]) push(1); else begin acmd_cnt = acmd_cnt + 1; push(acmd_cnt >= 3 ? 0 : 1); end end
            else if (c == 58) begin push(0); push(8'hC0); push(8'hFF); push(8'h80); push(0); end
            else if (c == 17) begin
                push(0); push(8'hFF); push(8'hFE);
                for (i = 0; i < 512; i = i + 1) push(img[arg * 512 + i]);
                push(8'h12); push(8'h34);
            end else push(4);
        end
    endtask
    task byte_start;
        begin
            if (cmdn > 0) rxs = 8'hFF;
            else if (qh < qt) begin rxs = q[qh % 1024]; qh = qh + 1; end
            else rxs = 8'hFF;
            osh = rxs; miso <= rxs[7];
        end
    endtask
    integer bitn = 0; reg [7:0] insh; reg [7:0] osh = 8'hFF;
    always @(negedge cs_n) begin cmdn = 0; qh = 0; qt = 0; bitn = 0; byte_start; end
    always @(posedge cs_n) begin cmdn = 0; qh = 0; qt = 0; bitn = 0; miso <= 1; end
    always @(posedge sck) if (!cs_n) begin
        insh = {insh[6:0], mosi}; bitn = bitn + 1;
        if (bitn == 8) begin
            bitn = 0;
            if (cmdn > 0) begin cmd[cmdn] = insh; cmdn = cmdn + 1; if (cmdn == 6) begin cmdn = 0; docmd; if (qh < qt) qh = qh + 1; end end
            else if ((insh & 8'hC0) == 8'h40) begin cmd[0] = insh; cmdn = 1; end
        end
    end
    always @(negedge sck) if (!cs_n) begin
        if (bitn == 0) byte_start; else miso <= osh[7 - bitn];
    end

    // ---- 窓キャプチャ ----
    reg [7:0] w [0:5][0:262143]; integer ii, jj;
    initial for (ii = 0; ii < 6; ii = ii + 1) for (jj = 0; jj < 262144; jj = jj + 1) w[ii][jj] = 8'hAA;
    always @(posedge clk) if (win_we && win_sel < 6) w[win_sel][win_addr] <= win_data;

    // ---- 再生 ----
    integer fl, r, nerr = 0, nrd = 0, nwr = 0; reg [7:0] kind; reg [15:0] a; reg [7:0] v; reg [8*200-1:0] imgf, logf, outf;
    task wait_idle; begin repeat (2) @(posedge clk); while (dut.spi_busy || dut.sbusy || dut.st_start || dut.cpu_start) @(posedge clk); end endtask
    integer lim = 0;
    initial begin
        if (!$value$plusargs("IMG=%s", imgf)) $finish;
        $value$plusargs("LOG=%s", logf); $value$plusargs("OUT=%s", outf);
        fl = $fopen(imgf, "rb"); imgsz = $fread(img, fl); $fclose(fl);
        fl = $fopen(logf, "r");
        repeat (4) @(posedge clk); rst_n = 1; repeat (4) @(posedge clk);
        while (!$feof(fl)) begin
            r = $fscanf(fl, "%s %h %h\n", kind, a, v);
            if (r == 3) begin
                if (kind == "W") begin
                    wait_idle; @(posedge clk); #1; sel = 1; we = 1; addr = a[7:0]; din = v; @(posedge clk); #1; sel = 0; we = 0; nwr = nwr + 1;
                end else if (a != 16'hE001 && a != 16'hE020) begin
                    wait_idle; #1; sel = 1; addr = a[7:0]; #1;
                    if (dout !== v) begin nerr = nerr + 1; if (nerr < 10) $display("MISMATCH read %h exp %h got %h (rd#%0d)", a, v, dout, nrd); end
                    sel = 0; nrd = nrd + 1;
                end
            end
        end
        wait_idle; repeat (4) @(posedge clk);
        $display("replayed writes=%0d reads=%0d mismatches=%0d done=%b status=%h", nwr, nrd, nerr, done, status);
        dump; $finish;
    end
    task dump; integer f, i, j, k; reg [8*260-1:0] nm;
        begin
            for (i = 0; i < 6; i = i + 1) begin
                $sformat(nm, "%0s/rtl_win%0d.bin", outf, i); f = $fopen(nm, "wb");
                for (j = 0; j < (i==0||i==1||i==4 ? 4096 : i==2 ? 16384 : i==3 ? 262144 : 65536); j = j + 1) $fwrite(f, "%c", w[i][j]);
                $fclose(f);
            end
            $sformat(nm, "%0s/rtl_ext.txt", outf); f = $fopen(nm, "w");
            for (i = 0; i < 3; i = i + 1) for (j = 0; j < 8; j = j + 1) if (dut.ex_v[i*8+j]) $fwrite(f, "%0d %0d %0d %0d\n", i, j, dut.ex_lba[i*8+j], dut.ex_ns[i*8+j]);
            $fclose(f);
            $sformat(nm, "%0s/rtl_regs.txt", outf); f = $fopen(nm, "w");
            $fwrite(f, "status %h done %b types %h %h %h cfg", status, done, t0, t1, t2);
            for (k = 0; k < 9; k = k + 1) $fwrite(f, " %h", cfg_flat[k*8 +: 8]);
            $fwrite(f, "\n"); $fclose(f);
        end
    endtask
endmodule
