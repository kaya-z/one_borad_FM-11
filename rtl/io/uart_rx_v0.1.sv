// uart_rx_v0.1.sv  版: 0.1  作成: 2026-12-06  ライセンス: MIT
// 汎用 UART 受信。データ長 dl（0=5,1=6,2=7,3=8 ビット）、パリティ許可 pen / 奇数 podd。LSB ファースト。ストップは最初の 1 ビットだけ検査する。
// div = 1 ビットあたりのクロック数 - 1。valid は 1 クロックのパルス（ストップビットの中央で出す）。data は右詰め。
module uart_rx (
    input  wire clk, input wire rst_n, input wire rx, input wire [15:0] div,
    input  wire [1:0] dl, input wire pen, input wire podd,
    output reg [7:0] data, output reg valid, output reg perr, output reg ferr);
    reg rx_d, rx_s; reg [1:0] st; reg [15:0] cnt; reg [3:0] bi; reg [7:0] sh; reg par;
    localparam IDLE = 2'd0, START = 2'd1, BITS = 2'd2, STOP = 2'd3;
    wire [3:0] nb = {2'b00, dl} + 4'd5;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin rx_d <= 1; rx_s <= 1; st <= IDLE; cnt <= 0; bi <= 0; sh <= 0; par <= 0; data <= 0; valid <= 0; perr <= 0; ferr <= 0; end
        else begin
            rx_d <= rx; rx_s <= rx_d; valid <= 0;
            case (st)
                IDLE: if (!rx_s) begin st <= START; cnt <= {1'b0, div[15:1]}; end        // 開始ビットの中央まで待つ
                START: if (cnt == 0) begin
                        if (!rx_s) begin st <= BITS; cnt <= div; bi <= 0; sh <= 0; par <= 0; end else st <= IDLE;   // 短いパルスは捨てる
                    end else cnt <= cnt - 16'd1;
                BITS: if (cnt == 0) begin
                        cnt <= div;
                        if (bi < nb) begin sh[bi[2:0]] <= rx_s; par <= par ^ rx_s; bi <= bi + 4'd1; if (bi + 4'd1 == nb && !pen) bi <= 4'd15; end
                        else begin perr <= ((par ^ rx_s) != podd); bi <= 4'd15; end   // パリティ・ビット
                        if (bi == 4'd15 || (bi + 4'd1 == nb && !pen) || (bi == nb)) st <= STOP;
                    end else cnt <= cnt - 16'd1;
                STOP: if (cnt == 0) begin
                        ferr <= ~rx_s; data <= sh; valid <= 1; st <= IDLE; if (!pen) perr <= 0;
                    end else cnt <= cnt - 16'd1;
            endcase
        end
    end
endmodule
