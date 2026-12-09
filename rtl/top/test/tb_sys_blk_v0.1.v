// tb_sys_blk_v0.1.v（版 0.1、2026-12-06、MIT）。emulator/Fm11gtk/fpga/tb/tb_sys.v から派生（ストレージ部を fm11_storage に置換）。
// 元: tb_sys.v : system test  fm11_mdc + sd_backend + SPI SD card model (FAT32 image with HD0.IMG).
// CPU bus and DMAC strobes are modelled as in tb_mdc.v; data are checked end to end:
//   MDC command -> sector request -> FAT32 extent lookup -> SD block read/write -> DMA bytes.
`timescale 1ns/1ps
module tb_sys;
    reg clk = 0;
    always #5 clk = ~clk;
    reg rst_n = 0;

    // ---- FM-11 bus model ----
    reg  [7:0] ab = 0;
    reg        page_fd = 0, eb = 0, rwb = 1, ioihb_n = 1, busack_n = 1;
    reg  [7:0] db_drv = 0;
    reg        db_drv_en = 0;
    wire [7:0] db_out;
    wire       db_drive, db_en, fd2c_low, irq_oc, busreq_oc;
    wire [7:0] DB = db_drv_en ? db_drv : ((db_drive & db_en) ? db_out : 8'hFF);

    // ---- core <-> backend ----
    wire        sd_req, sd_wr, sd_done, sd_err;
    wire [31:0] sd_lba;
    wire [7:0]  bb_addr, bb_din, bb_dout;
    wire        bb_we, media_ok;
    wire [31:0] img_sectors;
    wire [3:0]  status;
    wire        spi_sck, spi_mosi, spi_cs_n, spi_miso;

    fm11_mdc core (
        .clk(clk), .rst_n(rst_n), .ab(ab), .page_fd(page_fd), .sel_mdc_in(1'b0), .sel_2c_in(1'b0), .eb(eb), .rwb(rwb), .ioihb_n(ioihb_n),
        .busack_n(busack_n), .db_in(DB), .db_out(db_out), .db_drive(db_drive), .db_en(db_en),
        .fd2c_bit2_low(fd2c_low), .irq_oc(irq_oc), .busreq_oc(busreq_oc),
        .sd_req(sd_req), .sd_wr(sd_wr), .sd_lba(sd_lba), .sd_done(sd_done), .sd_err(sd_err),
        .bb_addr(bb_addr), .bb_din(bb_din), .bb_we(bb_we), .bb_dout(bb_dout),
        .media_ok(media_ok), .wp(1'b0), .img_sectors(img_sectors));

    // ---- ストレージ部（ローダ窓 + sd_spi + blk_svc）。ローダ自体の試験は別（rtl/loader/test）。ここでは、ローダが決めたエクステントを
    //      ローダ窓から書いて完了させ、実行時経路（mdc → blk_svc → sd_spi → カード）を検証する ----
    reg ld_sel = 0, ld_we = 0; reg [7:0] ld_addr = 0, ld_din = 0;
    wire [7:0] ld_dout, fd0_type, fd1_type, hd_type, ldr_status; wire ldr_done, sd_ready;
    wire [2:0] win_sel; wire win_we; wire [17:0] win_addr; wire [7:0] win_data; wire [71:0] cfg_flat;
    fm11_storage #(.DIV_INIT(8), .DIV_FAST(2)) st (
        .clk(clk), .rst_n(rst_n), .ld_sel(ld_sel), .ld_we(ld_we), .ld_re(1'b0), .ld_addr(ld_addr), .ld_din(ld_din), .ld_dout(ld_dout),
        .win_sel(win_sel), .win_we(win_we), .win_addr(win_addr), .win_data(win_data), .cfg_flat(cfg_flat),
        .fd0_type(fd0_type), .fd1_type(fd1_type), .hd_type(hd_type), .status(ldr_status), .done(ldr_done),
        .sck(spi_sck), .mosi(spi_mosi), .miso(spi_miso), .cs_n(spi_cs_n),
        .a_sd_req(sd_req), .a_sd_wr(sd_wr), .a_sd_lba(sd_lba), .a_sd_done(sd_done), .a_sd_err(sd_err),
        .a_bb_addr(bb_addr), .a_bb_din(bb_din), .a_bb_we(bb_we), .a_bb_dout(bb_dout), .a_media_ok(media_ok), .a_img_sectors(img_sectors),
        .b_req(1'b0), .b_file(2'd0), .b_off(32'd0), .b_len(11'd0), .b_wr(1'b0), .b_done(), .b_err(),
        .b_buf_addr(), .b_buf_wdata(), .b_buf_we(), .b_buf_rdata(8'd0), .sd_ready(sd_ready));
    task ldw; input [7:0] a; input [7:0] d; begin @(posedge clk); #1; ld_sel = 1; ld_we = 1; ld_addr = a; ld_din = d; @(posedge clk); #1; ld_sel = 0; ld_we = 0; end endtask

    // ---- SD card model (SDHC, NCR=2) ----
    reg [7:0] card [0:32*1024*1024-1];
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

    // ---- expected data ----
    function [7:0] fpat; input integer s; input integer i; fpat = (s * 7 + i * 3 + (s >> 8)) & 255; endfunction
    function [7:0] wpat; input integer s; input integer i; wpat = ~fpat(s, i) ^ 8'h5A; endfunction
    integer errors = 0, checks = 0;

    // ---- DMAC model ----
    reg        tb_dma_rd, tb_dma_new;           // new: expect/produce wpat instead of fpat
    integer    tb_dma_len, dma_bytes_done = 0, n;
    reg [31:0] tb_dma_lba;
    reg        cpu_busy = 0;
    reg [7:0]  got, expb;
    always begin
        @(posedge busreq_oc);
        while (cpu_busy) #10;
        ioihb_n = 0;
        n = 0;
        while (busreq_oc && n < 100000) begin
            repeat (6) @(posedge clk);
            expb = tb_dma_new ? wpat(tb_dma_lba + (dma_bytes_done / 256), dma_bytes_done % 256)
                              : fpat(tb_dma_lba + (dma_bytes_done / 256), dma_bytes_done % 256);
            if (!tb_dma_rd) begin db_drv = expb; db_drv_en = 1; rwb = 0; end else begin rwb = 1; db_drv_en = 0; end
            busack_n = 0;
            repeat (8) @(posedge clk);
            got = DB;
            if (tb_dma_rd && got !== expb) begin errors = errors + 1; if (errors < 10) $display("ERR DMA read byte %0d got %02x exp %02x (lba base %0d len %0d)", dma_bytes_done, got, expb, tb_dma_lba, tb_dma_len); end
            busack_n = 1; repeat (2) @(posedge clk); db_drv_en = 0;
            dma_bytes_done = dma_bytes_done + 1; n = n + 1;
            repeat (10) @(posedge clk);
            if (dma_bytes_done % 256 == 0 && dma_bytes_done < tb_dma_len) begin wait (!busreq_oc); @(posedge busreq_oc); end
            if (dma_bytes_done >= tb_dma_len) begin repeat (8) @(posedge clk); n = 100000; end
        end
        ioihb_n = 1;
    end

    task cpu_write; input [7:0] a; input [7:0] d;
        begin
            while (busreq_oc || ioihb_n == 0) #10;
            cpu_busy = 1; ab = a; page_fd = 1; rwb = 0; ioihb_n = 1; db_drv = d; db_drv_en = 1; eb = 0;
            #100; eb = 1; #250; eb = 0; #20; db_drv_en = 0; page_fd = 0; rwb = 1; #130; cpu_busy = 0;
        end
    endtask
    task cpu_read; input [7:0] a; output [7:0] d;
        begin
            while (busreq_oc || ioihb_n == 0) #10;
            cpu_busy = 1; ab = a; page_fd = 1; rwb = 1; ioihb_n = 1; db_drv_en = 0; eb = 0;
            #100; eb = 1; #230; d = DB; #20; eb = 0; page_fd = 0; #130; cpu_busy = 0;
        end
    endtask
    localparam C0 = 8'hC0, C1 = 8'hC1, C2 = 8'hC2;
    reg [7:0] c0v, rb;
    reg [7:0] resp [0:9];
    integer nres, npar, t;

    task run_cmd; input [7:0] cmd; input [63:0] pams;
        begin
            t = 0; cpu_read(C0, c0v);
            while (!(c0v & 8'h80) && t < 4000) begin t = t + 1; cpu_read(C0, c0v); end
            cpu_write(C0, cmd);
            npar = 0; cpu_read(C0, c0v);
            while ((c0v & 8'h20) && npar < 12) begin
                if (c0v & 8'h01) begin cpu_write(C1, pams[63 - 8 * npar -: 8]); npar = npar + 1; end
                cpu_read(C0, c0v);
            end
            t = 0;
            while (!(c0v & 8'h40) && t < 400000) begin t = t + 1; cpu_read(C0, c0v); end
            nres = 0; cpu_read(C0, c0v);
            while ((c0v & 8'h40) && nres < 12) begin
                if (c0v & 8'h01) begin cpu_read(C1, rb); resp[nres] = rb; nres = nres + 1; end
                cpu_read(C0, c0v);
            end
        end
    endtask

    // CHR (cyl 0, head h, rec r) -> lba with 8 heads x 32 sectors
    task do_rw;
        input is_wr; input [15:0] cyl; input [4:0] head; input [4:0] rec; input integer bytes; input newdata;
        reg [31:0] lba;
        begin
            lba = (cyl * 8 + head) * 32 + rec;
            dma_bytes_done = 0; tb_dma_len = bytes; tb_dma_rd = !is_wr; tb_dma_new = newdata; tb_dma_lba = lba;
            run_cmd(is_wr ? 8'h23 : 8'h22, {8'h00, 8'h00, cyl[15:8], cyl[7:0], 3'd0, head, 3'd0, rec, bytes[15:8], bytes[7:0]});
            checks = checks + 1;
            if (nres != 10 || resp[0][7:4] != 4'h1 || resp[1] != 0 || resp[2] != 0 || resp[3] != 8'h60) begin
                errors = errors + 1; $display("ERR cmd %02x lba=%0d result %02x %02x %02x %02x (n=%0d)", is_wr ? 8'h23 : 8'h22, lba, resp[0], resp[1], resp[2], resp[3], nres);
            end
            if (dma_bytes_done != bytes) begin errors = errors + 1; $display("ERR lba=%0d dma bytes %0d exp %0d", lba, dma_bytes_done, bytes); end
        end
    endtask

    integer fd, rc, ef, f_i, f_x, f_l, f_n, ntype;
    reg [8*200-1:0] imgf, extf;
    initial begin
        if (!$value$plusargs("IMG=%s", imgf)) imgf = "sd.img";
        if (!$value$plusargs("EXT=%s", extf)) extf = "ext.txt";
        fd = $fopen(imgf, "rb"); rc = $fread(card, fd); $fclose(fd);
        #100; rst_n = 1; repeat (4) @(posedge clk);
        // ローダが書くはずのエクステントと種別を、ローダ窓から書く
        ef = $fopen(extf, "r");
        ldw(8'h49, 8'd0);
        while (!$feof(ef)) begin
            rc = $fscanf(ef, "%d %d %d %d\n", f_i, f_x, f_l, f_n);
            if (rc == 4 && f_i == 2) begin
                ldw(8'h40, f_i); ldw(8'h41, f_x);
                ldw(8'h42, f_l[31:24]); ldw(8'h43, f_l[23:16]); ldw(8'h44, f_l[15:8]); ldw(8'h45, f_l[7:0]);
                ldw(8'h46, f_n[15:8]); ldw(8'h47, f_n[7:0]); ldw(8'h48, 8'd0);
            end
        end
        $fclose(ef);
        ldw(8'h72, 8'h0C); ldw(8'h81, 8'h01);
        t = 0; while (!sd_ready && t < 8000000) begin @(posedge clk); t = t + 1; end
        #3;
        $display("storage ready=%0d done=%0d media_ok=%0d img_sectors=%0d at %0t", sd_ready, ldr_done, media_ok, img_sectors, $time);
        if (!sd_ready) begin errors = errors + 1; $display("ERR card not ready"); end
        cpu_write(C2, 8'hE4);

        // read existing HD0.IMG sectors (file is fragmented: exercises the extent table)
        do_rw(0, 16'd0, 0, 0, 256, 0);
        do_rw(0, 16'd0, 0, 1, 256, 0);
        do_rw(0, 16'd0, 1, 8, 768, 0);          // 3 sectors
        do_rw(0, 16'd0, 4, 0, 1024, 0);         // 4 sectors (lba 128..131: crosses a 4 KB cluster / run area)
        // write new data and read it back
        do_rw(1, 16'd0, 2, 3, 256, 1);
        do_rw(1, 16'd0, 2, 4, 512, 1);          // 2 sectors, one SD block
        do_rw(0, 16'd0, 2, 3, 768, 1);
        do_rw(0, 16'd0, 2, 2, 256, 0);          // neighbour untouched
        do_rw(0, 16'd0, 2, 6, 256, 0);

        // 遠いシリンダ（複数エクステントをまたぐ）: 読み、書いて読み戻し
        do_rw(0, 16'd60, 3, 5, 512, 0); do_rw(0, 16'd150, 7, 31, 256, 0); do_rw(0, 16'd314, 7, 31, 256, 0); do_rw(0, 16'd314, 7, 30, 512, 0);
        do_rw(1, 16'd200, 2, 9, 768, 1); do_rw(0, 16'd200, 2, 9, 768, 1); do_rw(0, 16'd200, 2, 8, 256, 0); do_rw(1, 16'd314, 7, 31, 256, 1); do_rw(0, 16'd314, 7, 31, 256, 1);
        // CHR address beyond the 1.5 MB image must be reported as an error by the core
        do_rw(0, 16'd0, 7, 0, 256, 0);                       // head 7 rec 0 = lba 224: inside the image
        run_cmd(8'h22, {8'h00, 8'h00, 8'h04, 8'h00, 8'h00, 8'h00, 8'h01, 8'h00});    // cyl 0x400 = lba 262144 > 80640（イメージ範囲外）
        checks = checks + 1;
        if (resp[0][7:4] != 4'h8 || resp[1] != 8'h02) begin errors = errors + 1; $display("ERR out-of-image address accepted: %02x %02x %02x %02x", resp[0], resp[1], resp[2], resp[3]); end

        $display("card reads %0d writes %0d", rcount, wcount);
        $display("checks: %0d  errors: %0d", checks, errors);
        if (errors == 0) $display("PASS"); else $display("FAIL");
        $finish;
    end
    initial begin #1500000000; $display("TIMEOUT"); $display("FAIL"); $finish; end
endmodule
