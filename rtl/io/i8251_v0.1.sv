// i8251_v0.1.sv  版: 0.1  作成: 2026-12-06  ライセンス: MIT
// i8251 USART（COM0、$FD06 = データ、$FD07 = 制御/状態）の非同期モードのモデル。エミュレータ Rs232.cpp（Fm11RS232C）に準拠。
// ボーレートは外部の div（1 ビットあたりのクロック数 - 1）で固定。送受信は実時間（エミュレータの即時送信とは異なる）。
// 受信条件はエミュレータどおり (Cmd & 0x22) == 0x22（RTS と DTR）。DSR は常に 1。
module i8251 (
    input  wire clk, input wire rst_n, input wire [15:0] div,
    input  wire cs, input wire a0, input wire we, input wire re, input wire [7:0] din, output reg [7:0] dout,   // a0 = 0: データ、1: 制御/状態
    input  wire rxd, output wire txd,
    output wire irq_rx, output wire irq_tx);                                                                   // USARTIrq の bit2（RxRDY）、bit1（TxEN && TxRDY）
    reg [1:0] init; reg [7:0] mode, cmd; reg rxrdy, pe, oe, fe, hold_full; reg [7:0] hold, rdat;
    wire [1:0] dl = mode[3:2]; wire pen = mode[4]; wire podd = ~mode[5]; wire stop2 = (mode[7:6] == 2'b11);
    wire [7:0] rb; wire rv, rperr, rferr; wire txbusy; reg tx_start; reg [7:0] tx_d;
    uart_rx ur(.clk(clk), .rst_n(rst_n), .rx(rxd), .div(div), .dl(dl), .pen(pen), .podd(podd), .data(rb), .valid(rv), .perr(rperr), .ferr(rferr));
    uart_tx ut(.clk(clk), .rst_n(rst_n), .div(div), .dl(dl), .pen(pen), .podd(podd), .stop2(stop2), .start(tx_start), .data(tx_d), .tx(txd), .busy(txbusy));
    wire txen = cmd[0];
    wire txrdy = txen & ~hold_full; wire txempty = ~hold_full & ~txbusy;
    wire [7:0] stat = {1'b1, 1'b0, fe, oe, pe, txempty, rxrdy, txrdy};
    assign irq_rx = rxrdy; assign irq_tx = txen & txrdy;
    wire rx_ok = ((cmd & 8'h22) == 8'h22);
    always @* dout = a0 ? stat : rdat;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin init <= 0; mode <= 0; cmd <= 0; rxrdy <= 0; pe <= 0; oe <= 0; fe <= 0; hold_full <= 0; hold <= 0; rdat <= 0; tx_start <= 0; tx_d <= 0; end
        else begin
            tx_start <= 0;
            // 受信
            if (rv && rx_ok) begin
                if (rxrdy) oe <= 1; else begin rdat <= rb; rxrdy <= 1; pe <= rperr; fe <= rferr; end
            end
            // 送信: 保持レジスタ → シフタ
            if (hold_full && txen && !txbusy && !tx_start) begin tx_start <= 1; tx_d <= hold; hold_full <= 0; end
            if (cs && re && !a0) rxrdy <= 0;
            if (cs && we) begin
                if (!a0) begin hold <= din; hold_full <= 1; end
                else case (init)
                    2'd0: begin mode <= din; init <= (din[1:0] == 2'b00) ? 2'd1 : 2'd3; end
                    2'd1: init <= (mode[7] == 1'b0) ? 2'd2 : 2'd3;
                    2'd2: init <= 2'd3;
                    2'd3: begin
                        cmd <= din;
                        if (din[6]) begin init <= 0; rxrdy <= 0; pe <= 0; oe <= 0; fe <= 0; hold_full <= 0; cmd <= 0; end
                        else if (din[4]) begin pe <= 0; oe <= 0; fe <= 0; end
                    end
                endcase
            end
        end
    end
endmodule
