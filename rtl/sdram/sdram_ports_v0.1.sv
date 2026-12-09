// sdram_ports_v0.1.sv  版: 0.1  作成: 2026-12-06  ライセンス: MIT
// SDRAM の調停とポート変換。優先順位: メイン CPU > サブ ROM 読み出し > ローダ書き込み（映像用のポートは映像実装時に追加）。
// SDRAM のバイト・アドレス割り当て: 0x000000-0x0FFFFF メイン RAM 1 MB / 0x100000-0x107FFF サブ ROM（ROM1 = +0x0000、ROM2 = +0x4000）/ 0x140000-0x17FFFF 漢字イメージ 256 KB
//   （それ以降は VRAM などに予約）。ローダ宛先ウィンドウ: 1 = サブ ROM1、2 = サブ ROM2、3 = 漢字、5 = メイン RAM。その他は無視（別の BSRAM 宛先）。
`timescale 1ns/1ps
module sdram_ports (
    input  wire clk, input wire rst_n,
    // メイン（レベル要求。ack を見たら下げる）
    input  wire m_req, input wire m_we, input wire [19:0] m_addr, input wire [7:0] m_wdata, output reg m_ack, output reg [7:0] m_rdata,
    // サブ ROM 読み出し（1 クロックの要求パルス → 1 クロックの応答パルス）
    input  wire rq_req, input wire [14:0] rq_a, output reg rq_ack, output reg [7:0] rq_d,
    // ローダ書き込み（1 クロックのパルス）
    input  wire w_we, input wire [2:0] w_sel, input wire [17:0] w_addr, input wire [7:0] w_data,
    output reg  w_overrun,
    // コントローラ側
    output reg  c_req, output reg c_we, output reg [22:0] c_addr, output reg [7:0] c_wdata, input wire c_ack, input wire [7:0] c_rdata, input wire c_ready);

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
    reg r_pend; reg [14:0] r_pa;
    localparam A_IDLE = 0, A_BUSY = 1, A_GAP = 2;
    reg [1:0] ast; reg [1:0] who; reg [1:0] gap;
    always @(posedge clk) begin
        if (!rst_n) begin
            ast <= A_IDLE; who <= 0; gap <= 0; c_req <= 0; c_we <= 0; c_addr <= 0; c_wdata <= 0; m_ack <= 0; m_rdata <= 0; rq_ack <= 0; rq_d <= 0;
            w_pend <= 0; w_pa <= 0; w_pd <= 0; r_pend <= 0; r_pa <= 0; w_overrun <= 0;
        end else begin
            m_ack <= 0; rq_ack <= 0;
            if (rq_req) begin r_pend <= 1; r_pa <= rq_a; end
            if (w_we && w_ok) begin if (w_pend) w_overrun <= 1; w_pend <= 1; w_pa <= w_x; w_pd <= w_data; end
            case (ast)
                A_IDLE: if (c_ready) begin
                    if (m_req && !m_ack) begin who <= 0; c_req <= 1; c_we <= m_we; c_addr <= {3'd0, m_addr}; c_wdata <= m_wdata; ast <= A_BUSY; end
                    else if (r_pend) begin who <= 1; c_req <= 1; c_we <= 0; c_addr <= 23'h100000 + {8'd0, r_pa}; c_wdata <= 0; r_pend <= 0; ast <= A_BUSY; end
                    else if (w_pend) begin who <= 2; c_req <= 1; c_we <= 1; c_addr <= w_pa; c_wdata <= w_pd; w_pend <= 0; ast <= A_BUSY; end
                end
                A_BUSY: if (c_ack) begin
                    c_req <= 0; ast <= A_GAP; gap <= 2;
                    if (who == 0) begin m_ack <= 1; m_rdata <= c_rdata; end
                    else if (who == 1) begin rq_ack <= 1; rq_d <= c_rdata; end
                end
                A_GAP: begin if (gap <= 1) ast <= A_IDLE; else gap <= gap - 2'd1; end
                default: ast <= A_IDLE;
            endcase
        end
    end
endmodule
