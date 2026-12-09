// vid_test_top_v0.2.sv  版: 0.2  作成: 2026-12-06  ライセンス: MIT  映像 段階 2 の試験用結合（CRTC レジスタ入力付き）
module vid_test_top(input wire pclk, input wire rst_n, input wire [7:0] r1, r6, r10, r11, r12, r13, r14, r15, input wire e0b5,
    output wire [3:0] rgbi, output wire cur, output wire hs, vs, de, frame_start, output wire [9:0] tmds_b, tmds_g, tmds_r, output wire [7:0] rr, gg, bb);
    reg [7:0] cv_code_m [0:2047]; reg [7:0] cv_attr_m [0:2047]; reg [7:0] ank_m [0:4095];
    wire [10:0] cv_a; reg [7:0] cv_code, cv_attr, ank_q; wire [11:0] ank_a;
    always @(posedge pclk) begin cv_code <= cv_code_m[cv_a]; cv_attr <= cv_attr_m[cv_a]; ank_q <= ank_m[ank_a]; end
    vid_text vt(.pclk(pclk), .rst_n(rst_n), .r1(r1), .r6(r6), .r10(r10), .r11(r11), .r12(r12), .r13(r13), .r14(r14), .r15(r15), .e0b5(e0b5),
        .cv_a(cv_a), .cv_code(cv_code), .cv_attr(cv_attr), .ank_a(ank_a), .ank_q(ank_q), .rgbi(rgbi), .cur(cur), .hs(hs), .vs(vs), .de(de), .frame_start(frame_start));
    wire [7:0] r, g, b; rgbi2rgb cv(.i(rgbi), .cur(cur), .r(r), .g(g), .b(b)); assign rr = r; assign gg = g; assign bb = b;
    dvi_tx tx(.pclk(pclk), .rst_n(rst_n), .de(de), .hs(hs), .vs(vs), .r(r), .g(g), .b(b), .tmds_b(tmds_b), .tmds_g(tmds_g), .tmds_r(tmds_r));
endmodule
