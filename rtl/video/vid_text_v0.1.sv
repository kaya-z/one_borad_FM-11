// vid_text_v0.1.sv  版: 0.1  作成: 2026-12-06  ライセンス: MIT（自作）
// 映像 段階 1: 640x480@60Hz タイミング + キャラクタ表示（80 桁 x 25 行、8x16、中央 400 ライン）。ピクセル・クロック pclk（25.175 MHz 相当）で動く。
// メモリは外付け（同期読み出し、1 クロック遅れ）: キャラクタ VRAM のコードとアトリビュート（偶数/奇数を別配列にして同時に読む）、ANK ROM（{code, 行} → 8 ビット、LSB が左端）。
// アトリビュート（映像設計 §3、エミュレータ main.cpp Render）: bit0 = B、bit1 = R、bit2 = G、bit3 = Reverse、bit4 = Blink、bit5 = Intensity。コード $00 / $20 は字形なし（Reverse のときは背景だけ塗る）。
// グラフィックとの OR 合成、CRTC の桁数・文字高さ・カーソルは段階 2 以降（start_addr は反映）。
// タイミング（水平 800 = 表示 640 + FP 16 + SYNC 96 + BP 48、垂直 525 = 表示 480 + FP 10 + SYNC 2 + BP 33）。表示は x = 8..647 に置く（内部の都合）。テキストは垂直 40..439。
`timescale 1ns/1ps
module vid_text #(parameter BLINK_FRAMES = 19)(
    input  wire pclk, input wire rst_n,
    input  wire [10:0] start_addr,                  // CRTC R12/R13（セル単位。表示開始）
    output reg  [10:0] cv_a, input wire [7:0] cv_code, input wire [7:0] cv_attr,
    output wire [11:0] ank_a, input wire [7:0] ank_q,
    output reg  [3:0] rgbi, output reg hs, output reg vs, output reg de, output reg frame_start);

    reg [9:0] hx; reg [9:0] vy;
    wire hlast = (hx == 10'd799), vlast = (vy == 10'd524);
    wire [2:0] ph = hx[2:0] + 3'd3;                  // hx = 5 で 0
    // 垂直位置
    wire [9:0] ty = vy - 10'd40;                     // テキスト内ライン（vy >= 40 のとき）
    wire in_text_y = (vy >= 10'd40) && (vy < 10'd440);
    wire [3:0] ry = ty[3:0]; wire [4:0] row = ty[8:4] >= 5'd25 ? 5'd0 : ty[8:4];
    wire [6:0] row_m80 = 7'd0;                        // （未使用）
    // 行の先頭セル番号 = row * 80
    wire [10:0] row_base = {row, 6'd0} + {row, 4'd0};   // row*64 + row*16
    wire [9:0] cell_n = (hx - 10'd4) >> 3;           // ph == 7 のときの次セル
    reg [7:0] code_t, attr_t, attr_l; reg [7:0] sr; reg fetch_ok;
    assign ank_a = {cv_code, ry};
    reg [4:0] bl_cnt; reg blink_off;
    reg pix_text; reg [3:0] pix_fc; reg pix_rev; reg in_win;
    wire hvis = (hx >= 10'd8) && (hx < 10'd648);
    always @(posedge pclk) begin
        if (!rst_n) begin
            hx <= 0; vy <= 0; cv_a <= 0; code_t <= 0; attr_t <= 0; attr_l <= 0; sr <= 0; bl_cnt <= 0; blink_off <= 0;
            rgbi <= 0; hs <= 0; vs <= 0; de <= 0; frame_start <= 0; fetch_ok <= 0;
        end else begin
            frame_start <= 0;
            hx <= hlast ? 10'd0 : hx + 10'd1;
            if (hlast) begin vy <= vlast ? 10'd0 : vy + 10'd1; if (vlast) begin
                frame_start <= 1; if (bl_cnt == BLINK_FRAMES - 1) begin bl_cnt <= 0; blink_off <= ~blink_off; end else bl_cnt <= bl_cnt + 5'd1; end end
            // フェッチ（ph = 7 の終わりで次セルのアドレスを出す）
            if (ph == 3'd7 && hx >= 10'd4 && hx < 10'd644) cv_a <= (row_base + {1'b0, cell_n} + start_addr) & 11'h7FF;
            if (ph == 3'd1) begin code_t <= cv_code; attr_t <= cv_attr; end
            // シフトレジスタ: ph = 2 の終わりでロード、それ以外は右シフト（LSB = 左端）
            if (ph == 3'd2) begin
                sr <= (code_t == 8'h00 || code_t == 8'h20) ? 8'h00 : ank_q;
                attr_l <= attr_t;
            end else sr <= {1'b0, sr[7:1]};
            // 出力（1 クロック遅れで登録）
            de <= hvis && (vy < 10'd480);
            hs <= (hx >= 10'd664 && hx < 10'd760); vs <= (vy >= 10'd490 && vy < 10'd492);
            if (hvis && in_text_y && !(attr_l[4] && blink_off)) begin
                rgbi <= (sr[0] ^ attr_l[3]) ? {attr_l[5], attr_l[2], attr_l[1], attr_l[0]} : 4'd0;
            end else rgbi <= 4'd0;
        end
    end
endmodule

// RGBI → RGB（エミュレータ main.cpp coltab: 0/192/255、I のみ黒は 96）
module rgbi2rgb(input wire [3:0] i, output wire [7:0] r, g, b);
    wire [7:0] hi = 8'd255, lo = 8'd192;
    wire dark = (i == 4'b1000);
    assign r = dark ? 8'd96 : i[1] ? (i[3] ? hi : lo) : 8'd0;
    assign g = dark ? 8'd96 : i[2] ? (i[3] ? hi : lo) : 8'd0;
    assign b = dark ? 8'd96 : i[0] ? (i[3] ? hi : lo) : 8'd0;
endmodule
