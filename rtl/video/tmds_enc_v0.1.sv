// tmds_enc_v0.1.sv  版: 0.1  作成: 2026-12-06  ライセンス: MIT（自作。DVI 1.0 仕様の TMDS エンコード手順に基づく）
// 8 ビット → 10 ビット TMDS（1 チャネル）。de = 0 のときは制御コード（c1:c0）。
`timescale 1ns/1ps
module tmds_enc(input wire clk, input wire rst_n, input wire de, input wire [7:0] d, input wire c1, input wire c0, output reg [9:0] q);
    function [3:0] ones8(input [7:0] x); integer k; begin ones8 = 0; for (k = 0; k < 8; k = k + 1) ones8 = ones8 + x[k]; end endfunction
    wire [3:0] n1d = ones8(d);
    wire xnor_path = (n1d > 4'd4) || (n1d == 4'd4 && !d[0]);
    reg [8:0] qm; integer i;
    always @* begin
        qm[0] = d[0];
        for (i = 1; i < 8; i = i + 1) qm[i] = xnor_path ? ~(qm[i-1] ^ d[i]) : (qm[i-1] ^ d[i]);
        qm[8] = ~xnor_path;
    end
    wire [3:0] n1q = ones8(qm[7:0]); wire [3:0] n0q = 4'd8 - n1q;
    reg signed [5:0] cnt; reg signed [5:0] diff;
    always @* diff = $signed({2'b00, n1q}) - $signed({2'b00, n0q});
    always @(posedge clk) begin
        if (!rst_n) begin q <= 10'b1101010100; cnt <= 0; end
        else if (!de) begin
            cnt <= 0;
            case ({c1, c0}) 2'b00: q <= 10'b1101010100; 2'b01: q <= 10'b0010101011; 2'b10: q <= 10'b0101010100; default: q <= 10'b1010101011; endcase
        end else begin
            if (cnt == 0 || n1q == n0q) begin
                q[9] <= ~qm[8]; q[8] <= qm[8]; q[7:0] <= qm[8] ? qm[7:0] : ~qm[7:0];
                if (qm[8] == 1'b0) cnt <= cnt - diff; else cnt <= cnt + diff;
            end else begin
                if ((cnt > 0 && n1q > n0q) || (cnt < 0 && n0q > n1q)) begin
                    q[9] <= 1'b1; q[8] <= qm[8]; q[7:0] <= ~qm[7:0];
                    cnt <= cnt + (qm[8] ? 6'sd2 : 6'sd0) - diff;
                end else begin
                    q[9] <= 1'b0; q[8] <= qm[8]; q[7:0] <= qm[7:0];
                    cnt <= cnt - (qm[8] ? 6'sd0 : 6'sd2) + diff;
                end
            end
        end
    end
endmodule

// DVI 送信（3 チャネル）。出力は 10 ビット × 3（ピクセル・クロックごと）。シリアライザ（Gowin OSER10 等）は別（実機用トップで接続）。
module dvi_tx(input wire pclk, input wire rst_n, input wire de, input wire hs, input wire vs, input wire [7:0] r, g, b,
              output wire [9:0] tmds_b, tmds_g, tmds_r);
    tmds_enc eb(.clk(pclk), .rst_n(rst_n), .de(de), .d(b), .c1(vs), .c0(hs), .q(tmds_b));
    tmds_enc eg(.clk(pclk), .rst_n(rst_n), .de(de), .d(g), .c1(1'b0), .c0(1'b0), .q(tmds_g));
    tmds_enc er(.clk(pclk), .rst_n(rst_n), .de(de), .d(r), .c1(1'b0), .c0(1'b0), .q(tmds_r));
endmodule
