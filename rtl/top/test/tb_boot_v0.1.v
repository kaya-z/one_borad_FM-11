// tb_boot_v0.1.v  版: 0.1  作成: 2026-12-06  ライセンス: MIT
// ブート試験: fm11_main_top（CPU mc6809u + ブート ROM + FDC + DMAC + blk_svc + sd_spi）に実ブート ROM と SD カード・モデル（FD0.IMG を収めたもの）を接続し、
// ブート ROM が 2HD の IPL を $0400 へ読んで JMP $0400 するところまでを確認する。+ROM=boot6809.rom +IMG=card.img +FD=fb2hd00.img
`timescale 1ns/1ps
module tb_boot;
    reg clk = 0; always #5 clk = ~clk; reg rst_n = 0;
    wire spi_sck, spi_mosi, spi_cs_n, spi_miso;
    reg ld_sel = 0, ld_we = 0; reg [7:0] ld_addr = 0, ld_din = 0; wire [7:0] ld_dout; wire ldr_done; wire [7:0] ldr_status;
    wire mem_req, mem_we; wire [19:0] mem_addr; wire [7:0] mem_wdata; reg mem_ack = 0; reg [7:0] mem_rdata = 0;
    wire [15:0] cpu_pc; wire cpu_unimpl;
    fm11_main_top #(.CE_PERIOD(8), .FDC_FAST(1), .UCODE_FILE("ucode_v0.1.hex"), .ENTRY_FILE("entry_v0.1.hex"), .ROUTES_FILE("routes_v0.1.hex")) top(
        .clk(clk), .rst_n(rst_n), .dip(8'hBF), .mem_req(mem_req), .mem_we(mem_we), .mem_addr(mem_addr), .mem_wdata(mem_wdata), .mem_ack(mem_ack), .mem_rdata(mem_rdata),
        .ld_sel(ld_sel), .ld_we(ld_we), .ld_addr(ld_addr), .ld_din(ld_din), .ld_dout(ld_dout), .sck(spi_sck), .mosi(spi_mosi), .miso(spi_miso), .cs_n(spi_cs_n),
        .ldr_done(ldr_done), .ldr_status(ldr_status), .cpu_pc(cpu_pc), .cpu_unimpl(cpu_unimpl));
    // メモリ（1 MB、3 クロックで応答）
    reg [7:0] mem [0:1048575]; reg [1:0] mc = 0; integer nwr0400 = 0;
    always @(posedge clk) begin
        mem_ack <= 0;
        if (mem_req && !mem_ack) begin mc <= mc + 1; if (mc == 2) begin mc <= 0; mem_ack <= 1; if (mem_we) begin mem[mem_addr] <= mem_wdata; end else mem_rdata <= mem[mem_addr]; end end
    end
    // ---- SD card model (SDHC, NCR=2) ----
    reg [7:0] card [0:4*1024*1024-1];
    reg        miso_r = 1;
    assign spi_miso = spi_cs_n ? 1'bz : miso_r;
    reg [7:0]  rxs;
    integer    nbits = 0, mst = 0, cb = 0, waddr, wi, ii, rq_rd = 0, rq_wr = 0, acmd41_cnt = 0, wcount = 0, rcount = 0;
    reg [7:0]  obyte = 8'hFF;
    reg [7:0]  rq [0:2047];
    reg [5:0]  cmdn;
    reg [31:0] carg;
    reg        idle_state = 1, app_cmd = 0;
    task push; input [7:0] b; begin rq[rq_wr % 2048] = b; rq_wr = rq_wr + 1; end endtask
    task exec_cmd;
        integer base, j;
        begin
            case (cmdn)
            0:  begin idle_state = 1; push(8'hFF); push(8'hFF); push(8'h01); end
            8:  begin push(8'hFF); push(8'hFF); push(8'h01); push(0); push(0); push(1); push(8'hAA); end
            55: begin push(8'hFF); push(8'hFF); push(idle_state ? 8'h01 : 8'h00); end
            41: begin push(8'hFF); push(8'hFF); acmd41_cnt = acmd41_cnt + 1;
                      if (acmd41_cnt < 4) push(8'h01); else begin idle_state = 0; push(8'h00); end end
            58: begin push(8'hFF); push(8'hFF); push(8'h00); push(8'hC0); push(8'hFF); push(8'h80); push(8'h00); end
            17: begin push(8'hFF); push(8'hFF); push(8'h00); push(8'hFF); push(8'hFF); push(8'hFE);
                      base = carg * 512; rcount = rcount + 1;
                      for (j = 0; j < 512; j = j + 1) push(card[base + j]);
                      push(8'hAA); push(8'hBB); end
            24: begin push(8'hFF); push(8'hFF); push(8'h00); waddr = carg * 512; mst = 2; end
            default: begin push(8'hFF); push(8'hFF); push(8'h04); end
            endcase
            app_cmd = (cmdn == 55);
        end
    endtask
    task rx_byte; input [7:0] b;
        begin
            case (mst)
            0: if (b[7:6] == 2'b01) begin cmdn = b[5:0]; carg = 0; cb = 0; mst = 1; end
            1: begin if (cb < 4) carg = {carg[23:0], b}; cb = cb + 1; if (cb == 5) begin mst = 0; exec_cmd; end end
            2: if (b == 8'hFE) begin mst = 3; wi = 0; end
            3: begin card[waddr + wi] = b; wi = wi + 1; if (wi == 512) begin mst = 4; wi = 0; end end
            4: begin wi = wi + 1; if (wi == 2) begin push(8'h05); for (ii = 0; ii < 6; ii = ii + 1) push(8'h00); push(8'hFF); wcount = wcount + 1; mst = 0; end end
            endcase
        end
    endtask
    always @(negedge spi_cs_n) begin nbits = 0; obyte = 8'hFF; miso_r = 1'b1; end
    always @(posedge spi_sck) if (!spi_cs_n) begin
        rxs = {rxs[6:0], spi_mosi}; nbits = nbits + 1;
        if (nbits == 8) rx_byte(rxs);
    end
    always @(negedge spi_sck) if (!spi_cs_n) begin
        if (nbits == 8) begin
            nbits = 0;
            if (rq_rd < rq_wr) begin obyte = rq[rq_rd % 2048]; rq_rd = rq_rd + 1; end else obyte = 8'hFF;
            miso_r = obyte[7];
        end else miso_r = obyte[7 - nbits];
    end


    task ldw; input [7:0] a; input [7:0] d; begin @(posedge clk); #1; ld_sel = 1; ld_we = 1; ld_addr = a; ld_din = d; @(posedge clk); #1; ld_sel = 0; ld_we = 0; end endtask
    reg [8*200-1:0] romf, imgf, fdf; integer fd, rc, k, ok, t; reg [7:0] img [0:1021695];
    integer FD0LBA = 100;
    reg [15:0] lastpc = 0; integer same = 0;
    initial begin
        if (!$value$plusargs("ROM=%s", romf)) romf = "boot6809.rom";
        if (!$value$plusargs("FD=%s", fdf)) fdf = "fb2hd00.img";
        fd = $fopen(romf, "rb"); rc = $fread(top.bootrom, fd); $fclose(fd);
        fd = $fopen(fdf, "rb"); rc = $fread(img, fd); $fclose(fd);
        for (k = 0; k < 4*1024*1024; k = k + 1) card[k] = 8'hEE;
        for (k = 0; k < 1021696; k = k + 1) card[FD0LBA*512 + k] = img[k];
        for (k = 0; k < 1048576; k = k + 1) mem[k] = 8'h00;
        #100; rst_n = 1; repeat (4) @(posedge clk);
        // ローダが書くはずのエクステント（FD0 = lba 100、1996 ブロック）と種別を書いて完了
        ldw(8'h49, 8'd0); ldw(8'h40, 8'd0); ldw(8'h41, 8'd0); ldw(8'h42, 8'd0); ldw(8'h43, 8'd0); ldw(8'h44, FD0LBA[15:8]); ldw(8'h45, FD0LBA[7:0]);
        ldw(8'h46, 8'h07); ldw(8'h47, 8'hCC); ldw(8'h48, 8'd0); ldw(8'h70, 8'd1); ldw(8'h81, 8'd1);
        // $0400 に到達するまで待つ（PC の値で判定）。最大 40M クロック
        t = 0;
        while (cpu_pc != 16'h0400 && t < 400000000 && !cpu_unimpl) begin @(posedge clk); t = t + 1; if (t % 10000000 == 0) $display("t=%0d pc=%04x", t, cpu_pc); end
        $display("stopped: t=%0d pc=%04x unimpl=%b", t, cpu_pc, cpu_unimpl);
        ok = 1; for (k = 0; k < 128; k = k + 1) if (mem[16'h0400 + k] !== img[k]) ok = 0;
        $display("IPL at $0400 matches image[0..127]: %0d   first bytes %02x %02x %02x %02x", ok, mem[16'h0400], mem[16'h0401], mem[16'h0402], mem[16'h0403]);
        $display(cpu_pc == 16'h0400 && ok ? "BOOT PASS" : "BOOT FAIL"); $finish;
    end
endmodule
