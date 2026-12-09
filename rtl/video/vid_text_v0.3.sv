// vid_text_v0.3.sv  版: 0.3（v0.2 から: 水平/垂直カウンタ o_hx/o_vy を出力。グラフィック合成用）
// vid_text_v0.2.sv  版: 0.2  作成: 2026-12-06  ライセンス: MIT（自作）
// 映像 段階 2: v0.1（640x480@60Hz + キャラクタ表示）に、CRTC レジスタの反映（桁数 = R1*2、文字幅 = 640/桁数、行数 = R6、文字高さ = 400/行数、開始アドレス R12/R13、カーソル R10/R11/R14/R15）を追加。
// 挙動はエミュレータ（SubCpu.cpp SubCRTC、main.cpp Render）に合わせる: 桁数 40 のとき文字幅 16（字形は横 2 倍）、字形の行 16 以上は空白、カーソルは色反転（rgb を XOR）で、モード R10[6:5] = 0 常時、1 なし、2 速い点滅、3 遅い点滅。
// 割り算は垂直ブランキング中に逐次割り算器で 1 回だけ行う（桁数・行数・カーソル位置の変更は次のフレームから反映）。
// メモリは外付けの同期読み出し（1 クロック遅れ）: キャラクタ VRAM（コード/アトリビュートを別配列にして同時に読む）、ANK ROM（{コード, 行[3:0]}、LSB が左端）。
// タイミング: 水平 800（表示 640 を hx = 16..655 に置く、FP 16、SYNC 96、BP 48）、垂直 525（表示 480、FP 10、SYNC 2、BP 33）。テキストは垂直 40..439。
`timescale 1ns/1ps
module vid_text #(parameter BLINK_FRAMES = 19, parameter CUR_SLOW = 18, parameter CUR_FAST = 8)(
    input  wire pclk, input wire rst_n,
    input  wire [7:0] r1, r6, r10, r11, r12, r13, r14, r15, input wire e0b5,   // CRTC レジスタ（pclk に同期済み）
    output reg  [10:0] cv_a, input wire [7:0] cv_code, input wire [7:0] cv_attr,
    output wire [11:0] ank_a, input wire [7:0] ank_q,
    output wire [9:0] o_hx, output wire [9:0] o_vy,
    output reg  [3:0] rgbi, output reg cur, output reg hs, output reg vs, output reg de, output reg frame_start);

    // ---------------- 割り算（逐次、引き算の繰り返し）----------------
    reg [13:0] da, db; reg [13:0] dq, drm; reg dbusy, dstart; reg [13:0] dq_o, dr_o; reg ddone;
    always @(posedge pclk) begin
        ddone <= 0;
        if (!rst_n) dbusy <= 0;
        else if (dstart) begin dbusy <= 1; dq <= 0; drm <= da; end
        else if (dbusy) begin
            if (db == 0 || drm < db) begin dbusy <= 0; ddone <= 1; dq_o <= dq; dr_o <= drm; end
            else begin drm <= drm - db; dq <= dq + 14'd1; end
        end
    end
    // ---------------- フレームごとの設定（垂直ブランキング中に計算）----------------
    reg [7:0] cols; reg [7:0] rows; reg [5:0] csx; reg [5:0] csy; reg [10:0] start_l;
    reg [6:0] cur_cx; reg [7:0] cur_cy; reg [4:0] cur_s, cur_e; reg [1:0] cur_mode;
    reg [2:0] cfg_st;
    reg [9:0] hx, vy;
    wire hlast = (hx == 10'd799), vlast = (vy == 10'd524);
    always @(posedge pclk) begin
        dstart <= 0;
        if (!rst_n) begin cfg_st <= 0; cols <= 8'd80; rows <= 8'd25; csx <= 6'd8; csy <= 6'd16; start_l <= 0; cur_cx <= 0; cur_cy <= 0; cur_s <= 0; cur_e <= 0; cur_mode <= 0; end
        else case (cfg_st)
            0: if (vy == 10'd481 && hx == 10'd0) begin
                   cols <= (r1 == 0) ? 8'd80 : {r1[6:0], 1'b0}; rows <= (r6 == 0) ? 8'd25 : r6;
                   start_l <= {r12[1:0], r13[7:0], 1'b0} & 11'h7FF; cur_mode <= r10[6:5];
                   da <= 14'd640; db <= (r1 == 0) ? 14'd80 : {6'd0, r1[6:0], 1'b0}; dstart <= 1; cfg_st <= 1;
               end
            1: if (ddone) begin csx <= dq_o[5:0]; da <= 14'd400; db <= (rows == 0) ? 14'd25 : {6'd0, rows}; dstart <= 1; cfg_st <= 2; end
            2: if (ddone) begin
                   csy <= dq_o[5:0];
                   da <= (({r14, r15} - {r12, r13}) & 16'h0FFF) * 2 + {13'd0, e0b5}; db <= {6'd0, cols}; dstart <= 1; cfg_st <= 3;
               end
            3: if (ddone) begin
                   cur_cx <= dr_o[6:0]; cur_cy <= dq_o[7:0];
                   cur_s <= (r10[4:0] >= csy) ? csy[4:0] - 5'd1 : r10[4:0]; cur_e <= (r11[4:0] >= csy) ? csy[4:0] - 5'd1 : r11[4:0];
                   cfg_st <= 4;
               end
            4: if (vy == 10'd0) cfg_st <= 0;
            default: cfg_st <= 0;
        endcase
    end
    // ---------------- 水平/垂直カウンタと行カウンタ ----------------
    reg [7:0] row; reg [5:0] ry; reg [10:0] row_base; reg in_text;
    reg [5:0] pcx; reg [7:0] cnext; reg run;
    reg [7:0] code_t, attr_t, attr_l; reg [7:0] sr; reg ry_hi_t, ry_hi_l;
    reg [4:0] bl_cnt; reg blink_off; reg [4:0] cb_cnt; reg cur_ph;
    assign ank_a = {cv_code, ry[3:0]};
    assign o_hx = hx; assign o_vy = vy;
    wire hvis = (hx >= 10'd16) && (hx < 10'd656);
    wire [5:0] cw = csx;
    wire cell_end = (pcx == cw - 6'd1);
    wire dbl = (cw > 6'd8);
    always @(posedge pclk) begin
        if (!rst_n) begin
            hx <= 0; vy <= 0; row <= 0; ry <= 0; row_base <= 0; in_text <= 0; pcx <= 0; cnext <= 0; run <= 0; cv_a <= 0; code_t <= 0; attr_t <= 0; attr_l <= 0; sr <= 0;
            bl_cnt <= 0; blink_off <= 0; cb_cnt <= 0; cur_ph <= 1; rgbi <= 0; cur <= 0; hs <= 0; vs <= 0; de <= 0; frame_start <= 0; ry_hi_t <= 0; ry_hi_l <= 0;
        end else begin
            frame_start <= 0;
            hx <= hlast ? 10'd0 : hx + 10'd1;
            if (hlast) begin
                vy <= vlast ? 10'd0 : vy + 10'd1;
                if (vlast) begin
                    frame_start <= 1;
                    if (bl_cnt == BLINK_FRAMES - 1) begin bl_cnt <= 0; blink_off <= ~blink_off; end else bl_cnt <= bl_cnt + 5'd1;
                    if (cb_cnt >= ((cur_mode == 2'd2) ? CUR_FAST : CUR_SLOW) - 1) begin cb_cnt <= 0; cur_ph <= ~cur_ph; end else cb_cnt <= cb_cnt + 5'd1;
                end
                // 次のラインがテキストの何行目か
                if (vy == 10'd39) begin in_text <= 1; row <= 0; ry <= 0; row_base <= 0; end
                else if (in_text) begin
                    if (ry == csy - 6'd1) begin ry <= 0; row <= row + 8'd1; row_base <= row_base + {3'd0, cols}; if (row + 8'd1 >= rows) in_text <= 0; end
                    else ry <= ry + 6'd1;
                end
                if (vy == 10'd439) in_text <= 0;
            end
            // セルのパイプライン（pcx = セル内のピクセル位置。表示セルは cnext - 1）
            if (hx == 10'd15 - {4'd0, cw}) begin run <= 1; pcx <= 0; cnext <= 0; end
            else if (run) begin
                pcx <= cell_end ? 6'd0 : pcx + 6'd1;
                if (cell_end) cnext <= cnext + 8'd1;
                if (pcx == cw - 6'd4) cv_a <= (row_base + {3'd0, cnext} + start_l) & 11'h7FF;
                if (pcx == cw - 6'd2) begin code_t <= cv_code; attr_t <= cv_attr; ry_hi_t <= (ry >= 6'd16); end
                if (cell_end) begin
                    sr <= (code_t == 8'h00 || code_t == 8'h20 || ry_hi_t) ? 8'h00 : ank_q; attr_l <= attr_t; ry_hi_l <= ry_hi_t;
                end else if (!dbl || pcx[0]) sr <= {1'b0, sr[7:1]};
            end
            if (hlast) begin if (cw >= 6'd16) begin run <= 1; pcx <= 0; cnext <= 0; end else run <= 0; end   // 文字幅 16 は前のラインの最後からプリフェッチ（16 より広い文字幅は未対応）
            // 出力（1 クロック遅れで登録）
            de <= hvis && (vy < 10'd480);
            hs <= (hx >= 10'd672 && hx < 10'd768); vs <= (vy >= 10'd490 && vy < 10'd492);
            if (hvis && in_text && !(attr_l[4] && blink_off)) rgbi <= (sr[0] ^ attr_l[3]) ? {attr_l[5], attr_l[2], attr_l[1], attr_l[0]} : 4'd0;
            else rgbi <= 4'd0;
            cur <= hvis && in_text && (cur_mode != 2'd1) && (cur_mode == 2'd0 || cur_ph) && ((cnext - 8'd1) == {1'b0, cur_cx}) && (row == cur_cy) && (ry >= {1'b0, cur_s}) && (ry <= {1'b0, cur_e});
        end
    end
endmodule

// RGBI → RGB（エミュレータ main.cpp coltab: 0/192/255、I のみ黒は 96）。cur = 1 のとき色を反転（カーソル）。
module rgbi2rgb(input wire [3:0] i, input wire cur, output wire [7:0] r, g, b);
    wire [7:0] hi = 8'd255, lo = 8'd192;
    wire dark = (i == 4'b1000);
    wire [7:0] r0 = dark ? 8'd96 : i[1] ? (i[3] ? hi : lo) : 8'd0;
    wire [7:0] g0 = dark ? 8'd96 : i[2] ? (i[3] ? hi : lo) : 8'd0;
    wire [7:0] b0 = dark ? 8'd96 : i[0] ? (i[3] ? hi : lo) : 8'd0;
    assign r = cur ? ~r0 : r0; assign g = cur ? ~g0 : g0; assign b = cur ? ~b0 : b0;
endmodule
