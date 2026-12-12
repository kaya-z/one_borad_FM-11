// fm11_video_v0.5.sv  版: 0.5（v0.4 から: 400 ライン時の表示ページを 0 固定から {ページ bit1, 0} に。v0.4 までは 400 ラインの 2 画面目（ページ 2・3 = 後半 32KB）が表示できなかった。作成: 2026-12-12）
// fm11_video_v0.4.sv  版: 0.4（v0.3 から: 行バッファ gbuf の clk 側読み出し（gd_q、デバッグ用）を、同じクロックで同じ番地へ書くときだけ止める。pclk 側読み出しは別クロックで、合成は別の BSRAM を作る（表示用の写しだけ）。根拠: Gowin UG285-1.3.7E §3.3 注[1]。docs/FM11AD2P_sdram_timing_verify_v0.2.md §6）
// fm11_video_v0.3.sv  版: 0.3（v0.2 から: 行バッファ gbuf の読み出しポート gd_a/gd_q（clk 側）を追加。デバッグ用）
// fm11_video_v0.2.sv  版: 0.2  作成: 2026-12-06  ライセンス: MIT
// v0.2: グラフィック（3 プレーン 640x400）を追加。SDRAM の VRAM を行ごとに 8 ワード・バーストで取得して行バッファ（2 バンク）に入れ、pclk 側でパレット（$FD98-9F）を通して RGBI にし、
//   テキストと合成する（エミュレータ main.cpp Render と同じ: テキストの色が 0 以外ならテキスト、0 のときグラフィック。カーソルは合成後の色を反転）。
//   表示許可 $FDA0: bit1:0 != 0 でテキスト、bit3:2 != 0 でグラフィック（エミュレータ main.cpp: cramDisp/gramDisp）。
// v0.1: vid_text + ANK ROM（BSRAM。書き込みはシステム・クロック側のローダ窓 4）+ RGBI→RGB（カーソル反転）+ DVI エンコード。
// 取得の流れ: pclk 側が各ラインの先頭（垂直 39..438 のライン）で次のライン番号 gl（0..399）の取得を要求（トグル）→ システム側が受けて VRAM から取得して行バッファの bank = gl[0] に書く。表示は 1 ライン後。
// 行のワード番号 ix = (GVDad + 行 * 80 + x/8) & 0x7FFF（行 = 400 ライン時 gl、200 ライン時 gl/2）、VRAM ワード番号 = (ページ * 0x4000 + ix) & 0xFFFF（400 ライン時はページ {bit1, 0}）。
// ix0 が 8 の倍数でないため、8 ワード境界に揃えた 10〜11 回のバーストで取得し、行バッファの先頭からの位置 off = ix0 & 7 を保持する。
`timescale 1ns/1ps
module fm11_video(
    input  wire clk, input wire pclk, input wire rst_n,
    input  wire ank_we, input wire [11:0] ank_wa, input wire [7:0] ank_wd,
    input  wire [7:0] c_r1, c_r6, c_r10, c_r11, c_r12, c_r13, c_r14, c_r15, input wire c_e0b5,
    // グラフィック設定（システム・クロック側）: 表示開始アドレス、E2（bit6 = 400 ライン、bit4:3 = ページ、bit2:0 = パレット・マスク）、パレット 8 x 4 ビット、$FDA0
    input  wire [14:0] gvd_ad, input wire [7:0] gopt, input wire [31:0] pal, input wire [7:0] a0,
    output reg  v_req, output reg [15:0] v_wa, input wire v_ack, input wire v_valid, input wire [23:0] v_rd,
    output wire [10:0] cv_a, input wire [7:0] cv_code, input wire [7:0] cv_attr,
    input wire [7:0] gd_a, output reg [23:0] gd_q,
    output wire [9:0] tmds_b, tmds_g, tmds_r, output wire vid_hs, vid_vs, vid_de, output wire frame_start);
    reg [7:0] ank [0:4095]; reg [7:0] ank_q; wire [11:0] ank_a;
    always @(posedge clk) if (ank_we) ank[ank_wa] <= ank_wd;
    always @(posedge pclk) ank_q <= ank[ank_a];
    // ---- 設定値の pclk への受け渡し（ほぼ静的）----
    reg [112:0] s1, s2; reg rn1, rn2;
    always @(posedge pclk) begin
        s1 <= {a0, gopt, pal, c_e0b5, c_r15, c_r14, c_r13, c_r12, c_r11, c_r10, c_r6, c_r1}; s2 <= s1; rn1 <= rst_n; rn2 <= rn1;
    end
    wire [7:0] p_a0 = s2[112:105]; wire [7:0] p_gopt = s2[104:97]; wire [31:0] p_pal = s2[96:65];
    wire [3:0] rgbi_t; wire cur_t; wire hs, vs, de; wire [9:0] hx, vy;
    vid_text vt(.pclk(pclk), .rst_n(rn2), .r1(s2[7:0]), .r6(s2[15:8]), .r10(s2[23:16]), .r11(s2[31:24]), .r12(s2[39:32]), .r13(s2[47:40]), .r14(s2[55:48]), .r15(s2[63:56]), .e0b5(s2[64]),
        .cv_a(cv_a), .cv_code(cv_code), .cv_attr(cv_attr), .ank_a(ank_a), .ank_q(ank_q), .o_hx(hx), .o_vy(vy), .rgbi(rgbi_t), .cur(cur_t), .hs(hs), .vs(vs), .de(de), .frame_start(frame_start));

    // ================= 取得要求（pclk 側）=================
    reg lreq; reg [8:0] lgl;
    always @(posedge pclk) begin
        if (!rn2) begin lreq <= 0; lgl <= 0; end
        else if (hx == 10'd0 && vy >= 10'd39 && vy <= 10'd438) begin lreq <= ~lreq; lgl <= vy[8:0] - 9'd39; end
    end
    // ================= 取得（システム・クロック側）=================
    reg [23:0] gbuf [0:255]; reg [2:0] offr [0:1];
    reg lq1, lq2, lq3; reg [8:0] gl_c;
    localparam F_IDLE = 0, F_MUL = 1, F_REQ = 2, F_WAIT = 3;
    reg [1:0] fst; reg [8:0] row; reg [14:0] ix0; reg [3:0] kb, nb, bcnt; reg bank;
    wire [7:0] gb_wa = {bank, 7'd0} + {1'b0, kb, 3'b000} + {4'd0, bcnt}; wire gb_we = rst_n && (fst == F_WAIT) && v_valid;   // 書き込み（下の F_WAIT と同じ条件・番地）
    always @(posedge clk) if (!(gb_we && gb_wa == gd_a)) gd_q <= gbuf[gd_a];   // 同番地への書き込みと同時に読まない（UG285 §3.3 注[1]）
    wire m400 = gopt[6];
    wire [18:0] rm80 = {row, 6'd0} + {row, 4'd0};
    wire [14:0] g_base = {ix0[14:3] + {8'd0, kb}, 3'b000};
    wire [1:0] pg = m400 ? {gopt[4], 1'b0} : gopt[4:3];   // v0.5: 400 ライン時はページ 0/1 → 前半 32KB、2/3 → 後半 32KB（エミュレータ main.cpp の ofs &= 0x38000）
    always @(posedge clk) begin
        lq1 <= lreq; lq2 <= lq1; lq3 <= lq2; v_req <= 0;
        if (!rst_n) begin fst <= F_IDLE; row <= 0; ix0 <= 0; kb <= 0; nb <= 0; bcnt <= 0; bank <= 0; v_wa <= 0; gl_c <= 0; offr[0] <= 0; offr[1] <= 0; end
        else case (fst)
            F_IDLE: if (lq2 != lq3) begin gl_c <= lgl; bank <= lgl[0]; row <= m400 ? lgl : {1'b0, lgl[8:1]}; fst <= F_MUL; end
            F_MUL: begin
                ix0 <= (gvd_ad + rm80[14:0]) & 15'h7FFF; offr[bank] <= (gvd_ad[2:0] + rm80[2:0]); nb <= ((gvd_ad[2:0] + rm80[2:0]) == 3'd0) ? 4'd10 : 4'd11; kb <= 0; fst <= F_REQ;
            end
            F_REQ: begin v_req <= 1; v_wa <= {pg, 14'd0} + {1'b0, g_base}; bcnt <= 0; fst <= F_WAIT; end
            F_WAIT: begin
                if (v_valid) begin gbuf[{bank, 7'd0} + {1'b0, kb, 3'b000} + {4'd0, bcnt}] <= v_rd; bcnt <= bcnt + 4'd1; end
                if (v_ack) begin if (kb == nb - 4'd1) fst <= F_IDLE; else begin kb <= kb + 4'd1; fst <= F_REQ; end end
            end
        endcase
    end
    // ================= 表示（pclk 側）=================
    wire [9:0] hx2 = hx + 10'd1; wire [9:0] xx = hx2 - 10'd16;
    wire gv0 = (hx2 >= 10'd16) && (hx2 < 10'd656) && (vy >= 10'd40) && (vy < 10'd440);
    wire bk_d = vy[0]; wire [2:0] off_d = offr[bk_d];
    wire [7:0] raddr = {bk_d, 7'd0} + {4'd0, off_d} + {1'b0, xx[9:3]};
    reg [23:0] gwq; reg [2:0] xb1; reg gv1;
    reg [3:0] gpix;
    wire [2:0] da = {gwq[16 + (7 - xb1)], gwq[8 + (7 - xb1)], gwq[7 - xb1]};
    wire [2:0] palx = da & p_gopt[2:0];
    always @(posedge pclk) begin
        gwq <= gbuf[raddr]; xb1 <= xx[2:0]; gv1 <= gv0;
        gpix <= gv1 ? p_pal[4 * palx +: 4] : 4'd0;
    end
    wire t_en = (p_a0[1:0] != 2'b00); wire g_en = (p_a0[3:2] != 2'b00);
    wire [3:0] rt = t_en ? rgbi_t : 4'd0;
    wire [3:0] rgbi = (rt != 4'd0) ? rt : (g_en ? gpix : 4'd0);
    wire [7:0] r, g, b; rgbi2rgb cv(.i(rgbi), .cur(cur_t & t_en), .r(r), .g(g), .b(b));
    dvi_tx tx(.pclk(pclk), .rst_n(rn2), .de(de), .hs(hs), .vs(vs), .r(r), .g(g), .b(b), .tmds_b(tmds_b), .tmds_g(tmds_g), .tmds_r(tmds_r));
    assign vid_hs = hs; assign vid_vs = vs; assign vid_de = de;
endmodule
