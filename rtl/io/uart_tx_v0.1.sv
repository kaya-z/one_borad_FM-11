// uart_tx_v0.1.sv  版: 0.1  作成: 2026-12-06  ライセンス: MIT
// 汎用 UART 送信。データ長 dl（0=5..3=8）、パリティ許可 pen / 奇数 podd、ストップ 2 ビット許可 stop2。LSB ファースト。
// start（1 クロックのパルス）で data を送出開始。busy = 送信中（最後のストップビットが終わるまで 1）。
module uart_tx (
    input  wire clk, input wire rst_n, input wire [15:0] div,
    input  wire [1:0] dl, input wire pen, input wire podd, input wire stop2,
    input  wire start, input wire [7:0] data, output reg tx, output wire busy);
    reg [10:0] sh; reg [4:0] left; reg [15:0] cnt;      // sh: データ + パリティ + ストップを LSB から送る（開始ビットは start 時に tx へ直接）
    assign busy = (left != 0);
    wire [3:0] nb = {2'b00, dl} + 4'd5;
    wire [3:0] np = nb + (pen ? 4'd1 : 4'd0);            // データ + パリティのビット数
    reg [7:0] m; reg p; integer i; reg [10:0] fr;
    always @* begin
        m = data & (8'hFF >> (4'd8 - nb)); p = 0;
        for (i = 0; i < 8; i = i + 1) p = p ^ m[i];
        fr = {3'b000, m};
        if (pen) fr = fr | ({10'd0, (p ^ podd)} << nb);
        fr = fr | ~((11'd1 << np) - 11'd1);               // np ビットより上はストップ（1）
    end
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin tx <= 1; sh <= 11'h7FF; left <= 0; cnt <= 0; end
        else if (left == 0) begin
            tx <= 1;
            if (start) begin tx <= 0; cnt <= div; sh <= fr; left <= {1'b0, np} + (stop2 ? 5'd2 : 5'd1) + 5'd1; end
        end else if (cnt == 0) begin
            cnt <= div; left <= left - 5'd1;
            tx <= (left == 5'd1) ? 1'b1 : sh[0]; sh <= {1'b1, sh[10:1]};
        end else cnt <= cnt - 16'd1;
    end
endmodule
