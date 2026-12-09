// fdc_pos_v0.1.v  版: 0.1  作成: 2026-12-06  ライセンス: MIT
// FDC のセクタ位置（イメージ内バイト・オフセット）の計算。組み合わせ回路（乗算器なし、シフト加算）。
// 2HD 標準(FDD_2HD_256, 1,021,696 B、77 トラック×2 面×26 セクタ): トラック 0 面 0 は 128 B/セクタ、他は 256 B。
//   エミュレータ MainCpu.cpp の fddImageTab 展開（トラック→面→セクタの順に詰める）と同じ。
// 論理ドライブ種別がこれ以外（2HD_512 等）は未対応（ovf=1）。HDD は fm11_mdc.v が自前で LBA を計算するので含めない。
// sector は 1 始まり。len_128 = 1 なら 128 B。範囲外（トラック > 76、セクタ 0 か > 26）は bad=1。
`timescale 1ns/1ps
module fdc_pos (
    input  wire [6:0]  track, input wire side, input wire [5:0] sector,
    output wire [31:0] offset, output wire len_128, output wire bad);
    wire [5:0] s1 = sector - 6'd1;
    wire [6:0] t1 = track - 7'd1;
    wire [7:0] n  = {t1, 1'b0} + {7'd0, side};             // (t-1)*2 + h
    wire [12:0] n26 = {n, 4'b0} + {n, 3'b0} + {n, 1'b0};   // n*26
    wire [31:0] trk = 32'd9984 + {11'd0, n26, 8'b0};       // 9984 + n*26*256
    wire t0 = (track == 7'd0);
    assign offset = !t0 ? trk + {16'd0, s1, 8'b0}
                  : (!side ? {17'd0, s1, 7'b0} : 32'd3328 + {16'd0, s1, 8'b0});
    assign len_128 = t0 & ~side;
    assign bad = (track > 7'd76) || (sector == 6'd0) || (sector > 6'd26);
endmodule
