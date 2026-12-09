// dbg_pc_tx_v0.1.sv  版: 0.1  作成: 2026-12-07  ライセンス: MIT
// 実機デバッグ用: 約 0.31 秒（2^24 クロック）ごとに、その区間のメイン/サブ PC の最小・最大と状態を UART（115200 8N1）へ文字列で出す。
// 形式: "M5140-5163 S:CAB3-CAB3 F:xx\r\n"（F = {sub_unimpl,cpu_unimpl,ldr_done,sdram_ready,0,0,0,0} の 16 進 2 桁）。clk = 54 MHz 前提（div = 468）。
module dbg_pc_tx #(parameter [15:0] DIV = 16'd468, parameter WIN = 24)(
    input wire clk, input wire rst_n, input wire [15:0] mpc, input wire [15:0] spc, input wire [7:0] flg, output wire tx);
    reg [WIN-1:0] w; reg [15:0] mmin, mmax, smin, smax; reg [15:0] lmmin, lmmax, lsmin, lsmax; reg [7:0] lf;
    reg [5:0] idx; reg sending; reg start; reg [7:0] data; wire busy;
    uart_tx u(.clk(clk), .rst_n(rst_n), .div(DIV), .dl(2'd3), .pen(1'b0), .podd(1'b0), .stop2(1'b0), .start(start), .data(data), .tx(tx), .busy(busy));
    function [7:0] hx(input [3:0] n); hx = (n < 10) ? (8'h30 + n) : (8'h37 + n); endfunction
    reg [7:0] ch;
    always @* case (idx)
        0: ch = "M"; 1: ch = hx(lmmin[15:12]); 2: ch = hx(lmmin[11:8]); 3: ch = hx(lmmin[7:4]); 4: ch = hx(lmmin[3:0]);
        5: ch = "-"; 6: ch = hx(lmmax[15:12]); 7: ch = hx(lmmax[11:8]); 8: ch = hx(lmmax[7:4]); 9: ch = hx(lmmax[3:0]);
        10: ch = " "; 11: ch = "S"; 12: ch = ":"; 13: ch = hx(lsmin[15:12]); 14: ch = hx(lsmin[11:8]); 15: ch = hx(lsmin[7:4]); 16: ch = hx(lsmin[3:0]);
        17: ch = "-"; 18: ch = hx(lsmax[15:12]); 19: ch = hx(lsmax[11:8]); 20: ch = hx(lsmax[7:4]); 21: ch = hx(lsmax[3:0]);
        22: ch = " "; 23: ch = "F"; 24: ch = ":"; 25: ch = hx(lf[7:4]); 26: ch = hx(lf[3:0]); 27: ch = 8'h0D; default: ch = 8'h0A;
    endcase
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin w <= 0; mmin <= 16'hFFFF; mmax <= 0; smin <= 16'hFFFF; smax <= 0; idx <= 0; sending <= 0; start <= 0; data <= 0;
            lmmin <= 0; lmmax <= 0; lsmin <= 0; lsmax <= 0; lf <= 0; end
        else begin
            start <= 0; w <= w + 1'b1;
            if (mpc < mmin) mmin <= mpc; if (mpc > mmax) mmax <= mpc; if (spc < smin) smin <= spc; if (spc > smax) smax <= spc;
            if (&w) begin
                lmmin <= mmin; lmmax <= mmax; lsmin <= smin; lsmax <= smax; lf <= flg; sending <= 1; idx <= 0;
                mmin <= 16'hFFFF; mmax <= 0; smin <= 16'hFFFF; smax <= 0;
            end else if (sending && !busy && !start) begin
                data <= ch; start <= 1;
                if (idx == 28) sending <= 0; else idx <= idx + 1'b1;
            end
        end
    end
endmodule
