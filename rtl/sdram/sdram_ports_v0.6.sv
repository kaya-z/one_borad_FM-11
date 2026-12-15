// sdram_ports_v0.6.sv  版: 0.6（v0.5 から: メイン・ポートの応答 m_ack／m_rdata を 1 段飛ばす（案 C）。m_ack = (A_BUSY かつ who == 0 かつ c_ack) の組み合わせ、
//   m_rdata = c_rdata（コントローラのレジスタ出力）。メインの読み出しが 1 クロック短くなる。他のポートは変更なし。
//   設計: docs/FM11AD2P_memcycle_shorten_study_v0.1.md §3。作成: 2026-12-15）
// sdram_ports_v0.5.sv  版: 0.5（v0.4 から: Z80 ボードのポート z_* を追加。0x200000 + z_a[15:0]。優先順位は映像の次、ローダの前。設計: docs/FM11AD2P_z80bd_s2_design_v0.1.md）  作成: 2026-12-12  ライセンス: MIT
// sdram_ports_v0.4.sv  版: 0.4（v0.3 から: サブ ROM ポートのアドレス rq_a を 19 ビットに拡張。0x100000 + rq_a: bit18 = 漢字イメージ 0x140000-0x17FFFF）  作成: 2026-12-06  ライセンス: MIT
// sdram_ports_v0.3.sv  版: 0.3（v0.2 から: 映像ポート v_* を 8 ワード・バースト化。v_wa は 8 ワード境界（下位 3 ビットは無視）、v_valid + v_rd が 8 回、最後に v_ack）
// sdram_ports_v0.2.sv  版: 0.2（v0.1 から: サブ CPU の VRAM ポート g_*（32 ビット、プレーン別バイト選択）と、映像ライン読み出しポート v_*（32 ビット）を追加。優先順位: メイン > サブ ROM > サブ VRAM > 映像 > ローダ）
// sdram_ports_v0.1.sv  版: 0.1  作成: 2026-12-06  ライセンス: MIT
// SDRAM の調停とポート変換。優先順位: メイン CPU > サブ ROM 読み出し > ローダ書き込み（映像用のポートは映像実装時に追加）。
// VRAM: 0x180000-0x1BFFFF（64K ワード × 4 バイト。ワード = {未使用, プレーン 2 (Green), プレーン 1 (Red), プレーン 0 (Blue)}、ワード番号 = (ページ * 0x4000 + オフセット) & 0xFFFF）
// SDRAM のバイト・アドレス割り当て: 0x000000-0x0FFFFF メイン RAM 1 MB / 0x100000-0x107FFF サブ ROM（ROM1 = +0x0000、ROM2 = +0x4000）/ 0x140000-0x17FFFF 漢字イメージ 256 KB
//   （それ以降は VRAM などに予約）。ローダ宛先ウィンドウ: 1 = サブ ROM1、2 = サブ ROM2、3 = 漢字、5 = メイン RAM。その他は無視（別の BSRAM 宛先）。
`timescale 1ns/1ps
module sdram_ports (
    input  wire clk, input wire rst_n,
    // メイン（レベル要求。ack を見たら下げる）
    input  wire m_req, input wire m_we, input wire [19:0] m_addr, input wire [7:0] m_wdata, output wire m_ack, output wire [7:0] m_rdata,
    // サブ ROM 読み出し（1 クロックの要求パルス → 1 クロックの応答パルス）
    input  wire rq_req, input wire [18:0] rq_a, output reg rq_ack, output reg [7:0] rq_d,
    // サブ CPU の VRAM（1 クロックの要求パルス → 1 クロックの応答パルス。読みは g_rd = ワード）
    input  wire g_req, input wire g_we, input wire [15:0] g_wa, input wire [2:0] g_be, input wire [23:0] g_wd, output reg g_ack, output reg [23:0] g_rd,
    // 映像のライン読み出し（同上、読みのみ）
    input  wire v_req, input wire [15:0] v_wa, output reg v_ack, output reg v_valid, output reg [23:0] v_rd,
    // Z80 ボードの 64KB（レベル要求。ack を見たら下げる。メインと同じ）
    input  wire z_req, input wire z_we, input wire [15:0] z_a, input wire [7:0] z_wd, output reg z_ack, output reg [7:0] z_rd,
    input wire c_rvalid,
    // ローダ書き込み（1 クロックのパルス）
    input  wire w_we, input wire [2:0] w_sel, input wire [17:0] w_addr, input wire [7:0] w_data,
    output reg  w_overrun,
    // コントローラ側
    output reg c_burst, output reg  c_req, output reg c_we, output reg [22:0] c_addr, output reg [7:0] c_wdata, output reg c_w32, output reg [3:0] c_be, output reg [31:0] c_wdata32, input wire c_ack, input wire [7:0] c_rdata, input wire [31:0] c_rdata32, input wire c_ready);

    // ---- ローダ書き込みのアドレス変換と 1 段バッファ ----
    reg w_pend; reg [22:0] w_pa; reg [7:0] w_pd;
    reg w_ok; reg [22:0] w_x;
    always @* begin
        w_ok = 1; w_x = 0;
        case (w_sel)
            3'd1: w_x = 23'h100000 + {11'd0, w_addr[11:0]};
            3'd2: w_x = 23'h104000 + {9'd0, w_addr[13:0]};
            3'd3: w_x = 23'h140000 + {5'd0, w_addr[17:0]};
            3'd5: w_x = {5'd0, w_addr[17:0]};
            default: w_ok = 0;
        endcase
    end
    // ---- サブ ROM 要求の 1 段バッファ ----
    reg r_pend; reg [18:0] r_pa;
    localparam A_IDLE = 0, A_BUSY = 1, A_GAP = 2;
    reg g_pend, g_pwe; reg [15:0] g_pa; reg [2:0] g_pbe; reg [23:0] g_pwd; reg v_pend; reg [15:0] v_pa;
    reg [2:0] ast; reg [2:0] who; reg [1:0] gap;
    // v0.6（案 C）: メインの応答は組み合わせ。c_ack・c_rdata はコントローラのレジスタ出力なので、足すのは AND と選択だけ
    assign m_ack = (ast == A_BUSY) && (who == 3'd0) && c_ack;
    assign m_rdata = c_rdata;
    always @(posedge clk) begin
        if (!rst_n) begin
            ast <= A_IDLE; who <= 0; gap <= 0; c_req <= 0; c_burst <= 0; c_we <= 0; c_addr <= 0; c_wdata <= 0; z_ack <= 0; z_rd <= 0; rq_ack <= 0; rq_d <= 0; c_w32 <= 0; c_be <= 0; c_wdata32 <= 0; g_ack <= 0; g_rd <= 0; v_ack <= 0; v_valid <= 0; v_rd <= 0; g_pend <= 0; g_pwe <= 0; g_pa <= 0; g_pbe <= 0; g_pwd <= 0; v_pend <= 0; v_pa <= 0;
            w_pend <= 0; w_pa <= 0; w_pd <= 0; r_pend <= 0; r_pa <= 0; w_overrun <= 0;
        end else begin
            z_ack <= 0; rq_ack <= 0; g_ack <= 0; v_ack <= 0; v_valid <= (who == 4) && c_rvalid; v_rd <= c_rdata32[23:0];
            if (g_req) begin g_pend <= 1; g_pwe <= g_we; g_pa <= g_wa; g_pbe <= g_be; g_pwd <= g_wd; end
            if (v_req) begin v_pend <= 1; v_pa <= v_wa; end
            if (rq_req) begin r_pend <= 1; r_pa <= rq_a; end
            if (w_we && w_ok) begin if (w_pend) w_overrun <= 1; w_pend <= 1; w_pa <= w_x; w_pd <= w_data; end
            case (ast)
                A_IDLE: if (c_ready) begin
                    if (m_req && !m_ack) begin who <= 0; c_req <= 1; c_we <= m_we; c_addr <= {3'd0, m_addr}; c_wdata <= m_wdata; c_w32 <= 0; ast <= A_BUSY; end
                    else if (r_pend) begin who <= 1; c_req <= 1; c_we <= 0; c_addr <= 23'h100000 + {4'd0, r_pa}; c_wdata <= 0; c_w32 <= 0; r_pend <= 0; ast <= A_BUSY; end
                    else if (g_pend) begin who <= 3; c_req <= 1; c_we <= g_pwe; c_addr <= 23'h180000 + {5'd0, g_pa, 2'b00}; c_w32 <= 1; c_be <= {1'b0, g_pbe}; c_wdata32 <= {8'd0, g_pwd}; g_pend <= 0; ast <= A_BUSY; end
                    else if (v_pend) begin who <= 4; c_req <= 1; c_we <= 0; c_addr <= 23'h180000 + {5'd0, v_pa[15:3], 5'b0}; c_w32 <= 1; c_burst <= 1; v_pend <= 0; ast <= A_BUSY; end
                    else if (z_req && !z_ack) begin who <= 5; c_req <= 1; c_we <= z_we; c_addr <= 23'h200000 + {7'd0, z_a}; c_wdata <= z_wd; c_w32 <= 0; ast <= A_BUSY; end
                    else if (w_pend) begin who <= 2; c_req <= 1; c_we <= 1; c_addr <= w_pa; c_wdata <= w_pd; c_w32 <= 0; w_pend <= 0; ast <= A_BUSY; end
                end
                A_BUSY: if (c_ack) begin
                    c_req <= 0; c_burst <= 0; ast <= A_GAP; gap <= 2;
                    if (who == 0) begin end   // v0.6: m_ack／m_rdata は下の組み合わせ（1 段飛ばし）
                    else if (who == 1) begin rq_ack <= 1; rq_d <= c_rdata; end
                    else if (who == 3) begin g_ack <= 1; g_rd <= c_rdata32[23:0]; end
                    else if (who == 4) begin v_ack <= 1; end
                    else if (who == 5) begin z_ack <= 1; z_rd <= c_rdata; end
                end
                A_GAP: begin if (gap <= 1) ast <= A_IDLE; else gap <= gap - 2'd1; end
                default: ast <= A_IDLE;
            endcase
        end
    end
endmodule
