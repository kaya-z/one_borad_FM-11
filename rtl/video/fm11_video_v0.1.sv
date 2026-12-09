// fm11_video_v0.1.sv  版: 0.1  作成: 2026-12-06  ライセンス: MIT
// 映像ブロック（ピクセル・クロック pclk 動作）: vid_text + ANK ROM（BSRAM。書き込みはシステム・クロック側のローダ窓 4）+ RGBI→RGB（カーソル反転）+ DVI エンコード。
// CRTC レジスタ（システム・クロック側。ほぼ静的）は pclk へ 2 段のフリップフロップで受ける（複数ビットの同時変化は 1 フレーム限りの乱れとして許容）。
`timescale 1ns/1ps
module fm11_video(
    input  wire clk, input wire pclk, input wire rst_n,
    input  wire ank_we, input wire [11:0] ank_wa, input wire [7:0] ank_wd,
    input  wire [7:0] c_r1, c_r6, c_r10, c_r11, c_r12, c_r13, c_r14, c_r15, input wire c_e0b5,
    output wire [10:0] cv_a, input wire [7:0] cv_code, input wire [7:0] cv_attr,
    output wire [9:0] tmds_b, tmds_g, tmds_r, output wire vid_hs, vid_vs, vid_de, output wire frame_start);
    reg [7:0] ank [0:4095]; reg [7:0] ank_q; wire [11:0] ank_a;
    always @(posedge clk) if (ank_we) ank[ank_wa] <= ank_wd;
    always @(posedge pclk) ank_q <= ank[ank_a];
    reg [64:0] s1, s2; reg rn1, rn2;
    always @(posedge pclk) begin
        s1 <= {c_e0b5, c_r15, c_r14, c_r13, c_r12, c_r11, c_r10, c_r6, c_r1}; s2 <= s1; rn1 <= rst_n; rn2 <= rn1;
    end
    wire [3:0] rgbi; wire cur; wire hs, vs, de;
    vid_text vt(.pclk(pclk), .rst_n(rn2), .r1(s2[7:0]), .r6(s2[15:8]), .r10(s2[23:16]), .r11(s2[31:24]), .r12(s2[39:32]), .r13(s2[47:40]), .r14(s2[55:48]), .r15(s2[63:56]), .e0b5(s2[64]),
        .cv_a(cv_a), .cv_code(cv_code), .cv_attr(cv_attr), .ank_a(ank_a), .ank_q(ank_q), .rgbi(rgbi), .cur(cur), .hs(hs), .vs(vs), .de(de), .frame_start(frame_start));
    wire [7:0] r, g, b; rgbi2rgb cv(.i(rgbi), .cur(cur), .r(r), .g(g), .b(b));
    dvi_tx tx(.pclk(pclk), .rst_n(rn2), .de(de), .hs(hs), .vs(vs), .r(r), .g(g), .b(b), .tmds_b(tmds_b), .tmds_g(tmds_g), .tmds_r(tmds_r));
    assign vid_hs = hs; assign vid_vs = vs; assign vid_de = de;
endmodule
