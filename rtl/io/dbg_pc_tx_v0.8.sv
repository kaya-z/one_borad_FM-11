// dbg_pc_tx_v0.8.sv  版: 0.8（v0.7 から: tr_req で sub バス追跡 128 件を "[TR]"〜"[/TR]" で出す。1 行 8 件 x 16 行、各件は 8 桁の 16 進。tr_wp から古い順）
// dbg_pc_tx_v0.7.sv  版: 0.7（v0.6 から: ex4[47:0] を " i:hhhhhhhhhhhh" で追加。割り込み調査用 = {$FD03, $FD02, IRQ 立ち上がり回数, FIRQ 立ち上がり回数, IRQ ベクタ読み回数, FIRQ ベクタ読み回数}）
// dbg_pc_tx_v0.6.sv  版: 0.6（v0.5 から: gb_req で映像の行バッファ gbuf（256 エントリ x 24 ビット）を "[GB]"〜"[/GB]" で 8 エントリずつ 16 進ダンプ）
// dbg_pc_tx_v0.5.sv  版: 0.5（v0.4 から: 画面ダンプ。scr_req（パルス）で、デバッグ行の代わりに "[SCR]" 〜 "[/SCR]" の間にテキスト画面（cols×rows、印字不能は '.'）を出す）
// dbg_pc_tx_v0.4.sv  版: 0.4（v0.3 から: ex3[71:0] を " f:hhhhhh d:hhhhhhhh s:hhhh" で追加。ハング調査用）
// dbg_pc_tx_v0.3.sv  版: 0.3（v0.2 から: ex2[31:0] = {最後にサブへ渡したキーコード 16 ビット, 渡した回数 8 ビット, 受信バイト数 8 ビット} を " K:hhhh Q:nn B:nn" で追加）
// dbg_pc_tx_v0.2.sv  版: 0.2（v0.1 から: ex[47:0] を追加表示。FDC の最後のコマンド/トラック/セクタ/$34/ステータス/コマンド回数）  作成: 2026-12-08  ライセンス: MIT
// 実機デバッグ用: 約 0.31 秒（2^24 クロック）ごとに、メイン/サブ PC の最小・最大、状態、FDC 情報を UART（115200 8N1）へ文字列で出す。
// 形式: "M5140-5163 S:CAB3-CAB3 F:B0 C:80 T:00 R:02 H:01 P:10 N:07\r\n"（C=最後のコマンド T=トラック R=セクタ H=$34 P=最後に読んだステータス N=コマンド回数。いずれも 16 進）
module dbg_pc_tx #(parameter [15:0] DIV = 16'd468, parameter WIN = 24)(
    input wire clk, input wire rst_n, input wire [15:0] mpc, input wire [15:0] spc, input wire [7:0] flg, input wire [47:0] ex, input wire [31:0] ex2, input wire [71:0] ex3, input wire [47:0] ex4,
    input wire tr_req, input wire [6:0] tr_wp, output reg [6:0] tr_a, input wire [31:0] tr_q,
    input wire gb_req, output reg [7:0] gb_a, input wire [23:0] gb_d, input wire scr_req, input wire [7:0] scr_cols, input wire [7:0] scr_rows, input wire [10:0] scr_start, output reg [10:0] scr_a, input wire [7:0] scr_d, output wire tx);
    reg [WIN-1:0] w; reg [15:0] mmin, mmax, smin, smax; reg [15:0] lmmin, lmmax, lsmin, lsmax; reg [7:0] lf; reg [47:0] lex; reg [31:0] lex2; reg [71:0] lex3; reg [47:0] lex4;
    reg [6:0] idx; reg sending; reg start; reg [7:0] data; wire busy;
    uart_tx u(.clk(clk), .rst_n(rst_n), .div(DIV), .dl(2'd3), .pen(1'b0), .podd(1'b0), .stop2(1'b0), .start(start), .data(data), .tx(tx), .busy(busy));
    function [7:0] hx(input [3:0] n); hx = (n < 10) ? (8'h30 + n) : (8'h37 + n); endfunction
    reg [7:0] ch;
    // ---- 画面ダンプ ----
    reg pend, dmp; reg [2:0] dph; reg [7:0] dr, dc; reg [10:0] dbase; reg [1:0] dw; reg [3:0] di;
    // ---- sub バス追跡ダンプ ----
    reg tpend, tmp; reg [3:0] tph; reg [7:0] ti; reg [2:0] tdi; reg [2:0] tw; reg [31:0] tv; reg [3:0] tn;
    reg [7:0] th; always @* case (tdi) 0: th = 8'h0D; 1: th = 8'h0A; 2: th = "["; 3: th = "T"; 4: th = "R"; 5: th = "]"; 6: th = 8'h0D; default: th = 8'h0A; endcase
    reg [7:0] tf; always @* case (tdi) 0: tf = "["; 1: tf = "/"; 2: tf = "T"; 3: tf = "R"; 4: tf = "]"; 5: tf = 8'h0D; default: tf = 8'h0A; endcase
    reg gpend, gmp; reg [3:0] gph; reg [8:0] gi; reg [2:0] gdi; reg [2:0] gw; reg [23:0] gv; reg [3:0] gn;
    reg [7:0] gh; always @* case (gdi) 0: gh = 8'h0D; 1: gh = 8'h0A; 2: gh = "["; 3: gh = "G"; 4: gh = "B"; 5: gh = "]"; 6: gh = 8'h0D; default: gh = 8'h0A; endcase
    reg [7:0] gf; always @* case (gdi) 0: gf = "["; 1: gf = "/"; 2: gf = "G"; 3: gf = "B"; 4: gf = "]"; 5: gf = 8'h0D; default: gf = 8'h0A; endcase
    reg [7:0] hc; always @* case (di) 0: hc = 8'h0D; 1: hc = 8'h0A; 2: hc = "["; 3: hc = "S"; 4: hc = "C"; 5: hc = "R"; 6: hc = "]"; 7: hc = 8'h0D; default: hc = 8'h0A; endcase
    reg [7:0] fc; always @* case (di) 0: fc = "["; 1: fc = "/"; 2: fc = "S"; 3: fc = "C"; 4: fc = "R"; 5: fc = "]"; 6: fc = 8'h0D; default: fc = 8'h0A; endcase
    wire [7:0] pc_ch = (scr_d >= 8'h20 && scr_d <= 8'h7E) ? scr_d : 8'h2E;
    // 固定部（0..26）の後に " X:hh" を 6 個（各 5 文字: 27..56）、CR LF（57,58）
    wire [3:0] fld0 = 0; wire [2:0] fld = (idx - 7'd27) / 5; wire [2:0] pos = (idx - 7'd27) % 5;
    reg [7:0] fb; reg [7:0] fl;
    always @* begin
        case (fld) 0: begin fl = "C"; fb = lex[47:40]; end 1: begin fl = "T"; fb = lex[39:32]; end 2: begin fl = "R"; fb = lex[31:24]; end
                   3: begin fl = "H"; fb = lex[23:16]; end 4: begin fl = "P"; fb = lex[15:8]; end default: begin fl = "N"; fb = lex[7:0]; end endcase
        case (idx)
            0: ch = "M"; 1: ch = hx(lmmin[15:12]); 2: ch = hx(lmmin[11:8]); 3: ch = hx(lmmin[7:4]); 4: ch = hx(lmmin[3:0]);
            5: ch = "-"; 6: ch = hx(lmmax[15:12]); 7: ch = hx(lmmax[11:8]); 8: ch = hx(lmmax[7:4]); 9: ch = hx(lmmax[3:0]);
            10: ch = " "; 11: ch = "S"; 12: ch = ":"; 13: ch = hx(lsmin[15:12]); 14: ch = hx(lsmin[11:8]); 15: ch = hx(lsmin[7:4]); 16: ch = hx(lsmin[3:0]);
            17: ch = "-"; 18: ch = hx(lsmax[15:12]); 19: ch = hx(lsmax[11:8]); 20: ch = hx(lsmax[7:4]); 21: ch = hx(lsmax[3:0]);
            22: ch = " "; 23: ch = "F"; 24: ch = ":"; 25: ch = hx(lf[7:4]); 26: ch = hx(lf[3:0]);
            57: ch = " "; 58: ch = "K"; 59: ch = ":"; 60: ch = hx(lex2[31:28]); 61: ch = hx(lex2[27:24]); 62: ch = hx(lex2[23:20]); 63: ch = hx(lex2[19:16]);
            64: ch = " "; 65: ch = "Q"; 66: ch = ":"; 67: ch = hx(lex2[15:12]); 68: ch = hx(lex2[11:8]);
            69: ch = " "; 70: ch = "B"; 71: ch = ":"; 72: ch = hx(lex2[7:4]); 73: ch = hx(lex2[3:0]);
            74: ch = " "; 75: ch = "f"; 76: ch = ":"; 77: ch = hx(lex3[71:68]); 78: ch = hx(lex3[67:64]); 79: ch = hx(lex3[63:60]); 80: ch = hx(lex3[59:56]); 81: ch = hx(lex3[55:52]); 82: ch = hx(lex3[51:48]);
            83: ch = " "; 84: ch = "d"; 85: ch = ":"; 86: ch = hx(lex3[47:44]); 87: ch = hx(lex3[43:40]); 88: ch = hx(lex3[39:36]); 89: ch = hx(lex3[35:32]); 90: ch = hx(lex3[31:28]); 91: ch = hx(lex3[27:24]); 92: ch = hx(lex3[23:20]); 93: ch = hx(lex3[19:16]);
            94: ch = " "; 95: ch = "s"; 96: ch = ":"; 97: ch = hx(lex3[15:12]); 98: ch = hx(lex3[11:8]); 99: ch = hx(lex3[7:4]); 100: ch = hx(lex3[3:0]);
            101: ch = " "; 102: ch = "i"; 103: ch = ":";
            104: ch = hx(lex4[47:44]); 105: ch = hx(lex4[43:40]); 106: ch = hx(lex4[39:36]); 107: ch = hx(lex4[35:32]); 108: ch = hx(lex4[31:28]); 109: ch = hx(lex4[27:24]);
            110: ch = hx(lex4[23:20]); 111: ch = hx(lex4[19:16]); 112: ch = hx(lex4[15:12]); 113: ch = hx(lex4[11:8]); 114: ch = hx(lex4[7:4]); 115: ch = hx(lex4[3:0]);
            116: ch = 8'h0D; 117: ch = 8'h0A;
            default: case (pos) 0: ch = " "; 1: ch = fl; 2: ch = ":"; 3: ch = hx(fb[7:4]); default: ch = hx(fb[3:0]); endcase
        endcase
    end
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin w <= 0; mmin <= 16'hFFFF; mmax <= 0; smin <= 16'hFFFF; smax <= 0; idx <= 0; sending <= 0; start <= 0; data <= 0;
            lmmin <= 0; lmmax <= 0; lsmin <= 0; lsmax <= 0; lf <= 0; lex <= 0; lex2 <= 0; lex3 <= 0; lex4 <= 0; tpend <= 0; tmp <= 0; tph <= 0; ti <= 0; tdi <= 0; tw <= 0; tn <= 0; tv <= 0; tr_a <= 0; pend <= 0; dmp <= 0; dph <= 0; dr <= 0; dc <= 0; dbase <= 0; dw <= 0; di <= 0; scr_a <= 0; gpend <= 0; gmp <= 0; gph <= 0; gi <= 0; gdi <= 0; gw <= 0; gv <= 0; gn <= 0; gb_a <= 0; end
        else begin
            start <= 0; w <= w + 1'b1;
            if (mpc < mmin) mmin <= mpc; if (mpc > mmax) mmax <= mpc; if (spc < smin) smin <= spc; if (spc > smax) smax <= spc;
            if (scr_req) pend <= 1;
            if (gb_req) gpend <= 1;
            if (tr_req) tpend <= 1;
            if (!sending && !dmp && !gmp && !tmp && !pend && !gpend && tpend) begin tmp <= 1; tph <= 0; tdi <= 0; ti <= 0; tpend <= 0; end
            if (!sending && !dmp && !gmp && !tmp && !pend && gpend) begin gmp <= 1; gph <= 0; gdi <= 0; gi <= 0; gpend <= 0; end
            if (!sending && !dmp && !gmp && !tmp && pend) begin dmp <= 1; dph <= 0; di <= 0; pend <= 0; dr <= 0; dc <= 0; dbase <= scr_start; end
            if (&w && !dmp && !gmp && !tmp && !pend && !gpend && !tpend) begin
                lmmin <= mmin; lmmax <= mmax; lsmin <= smin; lsmax <= smax; lf <= flg; lex <= ex; lex2 <= ex2; lex3 <= ex3; lex4 <= ex4; sending <= 1; idx <= 0;
                mmin <= 16'hFFFF; mmax <= 0; smin <= 16'hFFFF; smax <= 0;
            end else if (tmp) begin
                case (tph)
                    0: if (!busy && !start) begin data <= th; start <= 1; if (tdi == 7) tph <= 1; else tdi <= tdi + 1'b1; end
                    1: begin tr_a <= tr_wp + ti[6:0]; tw <= 0; tph <= 2; end
                    2: if (tw == 3) begin tv <= tr_q; tn <= 4'd7; tph <= 3; end else tw <= tw + 1'b1;
                    3: if (!busy && !start) begin data <= hx(tv[31:28]); start <= 1; tv <= {tv[27:0], 4'd0}; if (tn == 0) tph <= 4; else tn <= tn - 1'b1; end
                    4: if (!busy && !start) begin data <= (ti[2:0] == 3'd7) ? 8'h0D : 8'h20; start <= 1; tph <= (ti[2:0] == 3'd7) ? 4'd5 : 4'd6; end
                    5: if (!busy && !start) begin data <= 8'h0A; start <= 1; tph <= 6; end
                    6: begin ti <= ti + 1'b1; tph <= (ti == 8'd127) ? 4'd7 : 4'd1; tdi <= 0; end
                    default: if (!busy && !start) begin data <= tf; start <= 1; if (tdi == 6) tmp <= 0; else tdi <= tdi + 1'b1; end
                endcase
            end else if (gmp) begin
                case (gph)
                    0: if (!busy && !start) begin data <= gh; start <= 1; if (gdi == 7) begin gph <= 1; end else gdi <= gdi + 1'b1; end
                    1: begin gb_a <= gi[7:0]; gw <= 0; gph <= 2; end
                    2: if (gw == 3) begin gv <= gb_d; gn <= 4'd5; gph <= 3; end else gw <= gw + 1'b1;
                    3: if (!busy && !start) begin data <= hx(gv[23:20]); start <= 1; gv <= {gv[19:0], 4'd0}; if (gn == 0) gph <= 4; else gn <= gn - 1'b1; end
                    4: if (!busy && !start) begin data <= (gi[2:0] == 3'd7) ? 8'h0D : 8'h20; start <= 1; gph <= (gi[2:0] == 3'd7) ? 4'd5 : 4'd6; end
                    5: if (!busy && !start) begin data <= 8'h0A; start <= 1; gph <= 6; end
                    6: begin gi <= gi + 1'b1; gph <= (gi == 9'd255) ? 4'd7 : 4'd1; gdi <= 0; end
                    default: if (!busy && !start) begin data <= gf; start <= 1; if (gdi == 6) gmp <= 0; else gdi <= gdi + 1'b1; end
                endcase
            end else if (dmp) begin
                case (dph)
                    0: if (!busy && !start) begin data <= hc; start <= 1; if (di == 8) dph <= 1; else di <= di + 1'b1; end
                    1: begin scr_a <= (dbase + dc) & 11'h7FF; dw <= 0; dph <= 2; end
                    2: if (dw == 2) dph <= 3; else dw <= dw + 1'b1;
                    3: if (!busy && !start) begin data <= pc_ch; start <= 1; dc <= dc + 1'b1; dph <= (dc + 1'b1 == scr_cols) ? 3'd4 : 3'd1; end
                    4: if (!busy && !start) begin data <= 8'h0D; start <= 1; dph <= 5; end
                    5: if (!busy && !start) begin data <= 8'h0A; start <= 1; dc <= 0; dbase <= dbase + scr_cols; dr <= dr + 1'b1; di <= 0; dph <= (dr + 1'b1 >= scr_rows) ? 3'd6 : 3'd1; end
                    default: if (!busy && !start) begin data <= fc; start <= 1; if (di == 7) dmp <= 0; else di <= di + 1'b1; end
                endcase
            end else if (sending && !busy && !start) begin
                data <= ch; start <= 1;
                if (idx == 117) sending <= 0; else idx <= idx + 1'b1;
            end
        end
    end
endmodule
