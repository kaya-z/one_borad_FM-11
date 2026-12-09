// vid_test_top_v0.1.sv  版: 0.1  作成: 2026-12-06  ライセンス: MIT  映像 段階 1 の試験用結合（vid_text + キャラクタ VRAM + ANK ROM + RGB 変換 + DVI）
module vid_test_top(input wire pclk, input wire rst_n, input wire [10:0] start_addr,
    output wire [3:0] rgbi, output wire hs, vs, de, frame_start, output wire [9:0] tmds_b, tmds_g, tmds_r, output wire [7:0] rr, gg, bb);
    reg [7:0] cv_code_m [0:2047]; reg [7:0] cv_attr_m [0:2047]; reg [7:0] ank_m [0:4095];
    wire [10:0] cv_a; reg [7:0] cv_code, cv_attr, ank_q; wire [11:0] ank_a;
    always @(posedge pclk) begin cv_code <= cv_code_m[cv_a]; cv_attr <= cv_attr_m[cv_a]; ank_q <= ank_m[ank_a]; end
    vid_text vt(.pclk(pclk), .rst_n(rst_n), .start_addr(start_addr), .cv_a(cv_a), .cv_code(cv_code), .cv_attr(cv_attr), .ank_a(ank_a), .ank_q(ank_q),
        .rgbi(rgbi), .hs(hs), .vs(vs), .de(de), .frame_start(frame_start));
    wire [7:0] r, g, b; rgbi2rgb cv(.i(rgbi), .r(r), .g(g), .b(b)); assign rr = r; assign gg = g; assign bb = b;
    dvi_tx tx(.pclk(pclk), .rst_n(rst_n), .de(de), .hs(hs), .vs(vs), .r(r), .g(g), .b(b), .tmds_b(tmds_b), .tmds_g(tmds_g), .tmds_r(tmds_r));
endmodule
