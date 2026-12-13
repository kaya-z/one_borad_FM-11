// ldr_regs_v0.3.v  版: 0.3（v0.2 から: 設定レジスタ 3（FDC_FAST）の既定値を 1 に。作成: 2026-12-13）
// ldr_regs_v0.2.v  版: 0.2（v0.1 から: 設定レジスタの既定値 DIP = $BF、MODE = $00。FM11.CFG が無い/キーが無いときに使われる）
// ldr_regs_v0.1.v  版: 0.1  作成: 2026-12-06  ライセンス: MIT
// ローダ・モードのレジスタ窓 $E000-$E0FF（docs/FM11AD2P_loader_design_v0.3.md §2）。
// 構成: spi_raw（SPI バイト・エンジン）+ ストリーマ（514 バイト取り込み、CRC32、窓書き込み）+ エクステント表 + 設定/状態。
// バス: sel（$E0xx 選択）と we/re は 1 クロックのパルス。dout は組み合わせ（addr で選択）。
`timescale 1ns/1ps
module spi_raw #(parameter DIV_SLOW = 80, parameter DIV_FAST = 2)(
    input  wire clk, input wire rst_n,
    input  wire fast,
    input  wire start, input wire [7:0] tx,
    output reg  busy, output reg [7:0] rx,
    output reg  sck, output reg mosi, input wire miso);
    reg [7:0] cdiv, sh; reg [3:0] cnt; reg [1:0] sm;
    wire [7:0] half = fast ? DIV_FAST : DIV_SLOW;
    always @(posedge clk) sm <= {sm[0], miso};
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin sck <= 0; mosi <= 1; busy <= 0; rx <= 8'hFF; cdiv <= 0; sh <= 8'hFF; cnt <= 0; end
        else if (busy) begin
            if (cdiv != 0) cdiv <= cdiv - 8'd1;
            else begin
                cdiv <= half - 8'd1;
                if (!sck) begin sck <= 1; end
                else begin
                    sck <= 0; rx <= {rx[6:0], sm[1]};   // 立ち下がり直前（ビット終端）で標本化: sync の遅れに強い
                    if (cnt == 4'd1) begin busy <= 0; mosi <= 1; end
                    else begin cnt <= cnt - 4'd1; mosi <= sh[6]; sh <= {sh[6:0], 1'b1}; end
                end
            end
        end else if (start) begin
            busy <= 1; sh <= tx; mosi <= tx[7]; cnt <= 4'd8; cdiv <= half - 8'd1; sck <= 0;
        end
    end
endmodule

module ldr_regs (
    input  wire clk, input wire rst_n,
    input  wire sel, input wire we, input wire re, input wire [7:0] addr, input wire [7:0] din,
    output reg  [7:0] dout,
    output wire sck, output wire mosi, input wire miso, output wire cs_n,
    output reg  win_we, output reg [2:0] win_sel, output reg [17:0] win_addr, output reg [7:0] win_data,
    input  wire [1:0] lk_file, input wire [2:0] lk_idx,
    output wire [31:0] lk_lba, output wire [15:0] lk_ns, output wire lk_valid,
    output wire [71:0] cfg_flat, output wire [7:0] fd0_type, fd1_type, hd_type,
    output reg  [7:0] status, output reg done);

    reg [7:0] spi_ctrl;
    assign cs_n = ~spi_ctrl[0];
    wire spi_busy; wire [7:0] spi_rx;
    reg  st_start; reg cpu_start;
    wire spi_start = cpu_start | st_start;
    reg [7:0] spi_tx;
    spi_raw u_spi(.clk(clk), .rst_n(rst_n), .fast(spi_ctrl[1]), .start(spi_start), .tx(spi_tx),
                  .busy(spi_busy), .rx(spi_rx), .sck(sck), .mosi(mosi), .miso(miso));

    // ---- ストリーマ ----
    reg [2:0]  dst; reg [7:0] ah, al, ch, cl;
    reg [17:0] ptr; reg [31:0] crc; reg [9:0] idx; reg [1:0] sst; reg sbusy;
    wire [9:0] cnt = {ch[1:0], cl};
    wire [31:0] crc_nx;
    function [31:0] crc8(input [31:0] c, input [7:0] d);
        integer k; reg [31:0] r;
        begin r = c ^ {24'd0, d};
            for (k = 0; k < 8; k = k + 1) r = r[0] ? (r >> 1) ^ 32'hEDB88320 : (r >> 1);
            crc8 = r; end
    endfunction
    assign crc_nx = crc8(crc, spi_rx);
    wire go = sel & we & (addr == 8'h20) & din[0];

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin sst <= 0; sbusy <= 0; st_start <= 0; win_we <= 0; ptr <= 0; crc <= 32'hFFFFFFFF; idx <= 0; end
        else begin
            st_start <= 0; win_we <= 0;
            if (sel & we & (addr == 8'h20)) begin
                if (din[2]) ptr <= {2'b00, ah, al};
                if (din[1]) crc <= 32'hFFFFFFFF;
            end
            case (sst)
            0: if (go) begin sbusy <= 1; idx <= 0; sst <= 1; end
            1: begin st_start <= 1; sst <= 2; end
            2: if (!spi_busy && !st_start) begin       // 1 バイト完了
                   if (idx < cnt && idx < 10'd512) begin
                       win_we <= 1; win_sel <= dst; win_data <= spi_rx;
                       if (dst == 3'd6) win_addr <= {8'd0, idx};
                       else begin win_addr <= ptr; ptr <= ptr + 18'd1; crc <= crc_nx; end
                   end
                   if (idx == 10'd513) begin sbusy <= 0; sst <= 0; end
                   else begin idx <= idx + 10'd1; sst <= 1; end
               end
            endcase
        end
    end

    // ---- エクステント表 ----
    reg [31:0] ex_lba [0:23]; reg [15:0] ex_ns [0:23]; reg [23:0] ex_v;
    reg [1:0] exf; reg [2:0] exi; reg [31:0] exl; reg [15:0] exn;
    wire [4:0] lkx = lk_file * 8 + lk_idx;
    assign lk_lba = ex_lba[lkx]; assign lk_ns = ex_ns[lkx]; assign lk_valid = ex_v[lkx];
    integer q;
    // ---- 設定 ----
    reg [7:0] cfg [0:8]; reg [7:0] ty [0:2];
    genvar g;
    generate for (g = 0; g < 9; g = g + 1) begin : cf assign cfg_flat[g*8 +: 8] = cfg[g]; end endgenerate
    assign fd0_type = ty[0]; assign fd1_type = ty[1]; assign hd_type = ty[2];

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            spi_ctrl <= 0; dst <= 0; ah <= 0; al <= 0; ch <= 0; cl <= 0; cpu_start <= 0; spi_tx <= 8'hFF;
            exf <= 0; exi <= 0; exl <= 0; exn <= 0; ex_v <= 0; status <= 0; done <= 0;
            for (q = 0; q < 9; q = q + 1) cfg[q] <= 0; cfg[0] <= 8'hBF; cfg[1] <= 8'h00; cfg[3] <= 8'h01;   // 既定: DIP = $BF、MODE = 0（200 ライン、6809）、FDC_FAST = 1（cfg[3] bit0）
            for (q = 0; q < 3; q = q + 1) ty[q] <= 0;
        end else begin
            cpu_start <= 0;
            if (sst == 1) spi_tx <= 8'hFF;
            if (sel & we) case (addr)
                8'h00: begin spi_tx <= din; cpu_start <= 1; end
                8'h02: spi_ctrl <= din;
                8'h21: dst <= din[2:0];
                8'h22: ah <= din; 8'h23: al <= din; 8'h24: ch <= din; 8'h25: cl <= din;
                8'h40: exf <= din[1:0]; 8'h41: exi <= din[2:0];
                8'h42: exl[31:24] <= din; 8'h43: exl[23:16] <= din; 8'h44: exl[15:8] <= din; 8'h45: exl[7:0] <= din;
                8'h46: exn[15:8] <= din; 8'h47: exn[7:0] <= din;
                8'h48: if (exf < 2'd3) begin ex_lba[exf*8+exi] <= exl; ex_ns[exf*8+exi] <= exn; ex_v[exf*8+exi] <= 1'b1; end
                8'h49: if (exf < 2'd3) for (q = 0; q < 8; q = q + 1) ex_v[exf*8+q] <= 1'b0;
                8'h70: ty[0] <= din; 8'h71: ty[1] <= din; 8'h72: ty[2] <= din;
                8'h80: status <= din;
                8'h81: done <= din[0];
                default: if (addr >= 8'h60 && addr < 8'h69) cfg[addr - 8'h60] <= din;
            endcase
        end
    end
    always @* begin
        dout = 8'h00;
        case (addr)
            8'h00: dout = spi_rx;
            8'h01: dout = {7'd0, spi_busy | cpu_start};
            8'h02: dout = spi_ctrl;
            8'h20: dout = {7'd0, sbusy};
            8'h26: dout = ~crc[31:24]; 8'h27: dout = ~crc[23:16]; 8'h28: dout = ~crc[15:8]; 8'h29: dout = ~crc[7:0];
            8'h70: dout = ty[0]; 8'h71: dout = ty[1]; 8'h72: dout = ty[2];
            8'h80: dout = status; 8'h81: dout = {7'd0, done};
            default: dout = (addr >= 8'h60 && addr < 8'h69) ? cfg[addr - 8'h60] : 8'h00;
        endcase
    end
endmodule
