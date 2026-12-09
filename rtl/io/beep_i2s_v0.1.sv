// beep_i2s_v0.1.sv  版: 0.1  作成: 2026-12-08  ライセンス: MIT
// FM-11 のブザー信号を Tang Nano 20K のオンボード MAX98357A（I2S アンプ）へ出す。
//  gate = 1 の間、TONE_HZ（既定 2000 Hz。エミュレータ Audio.h の仮定値）の矩形波を出す（サブの beep）。
//  lvl は PTM 出力経由のブザー（gate = 0 のとき、lvl に追従して ±振幅）。
//  I2S: 16 ビット × 2 チャンネル、BCLK = CLK_HZ / (2*BDIV)、フレーム = 32 BCLK（既定 54 MHz / 36 = 1.5 MHz、fs = 46.875 kHz）、MSB 先頭、WS 変化の 1 BCLK 後に MSB（標準 I2S）。
//  BCLK の立ち下がりで WS と DIN を変える（アンプは立ち上がりで取り込む）。左右同じ値。PA_EN は常に 1。
module beep_i2s #(parameter CLK_HZ = 54000000, parameter TONE_HZ = 2000, parameter BDIV = 18, parameter [15:0] AMP = 16'h0800) (
    input  wire clk, input wire rst_n, input wire gate, input wire lvl,
    output wire pa_en, output reg bck, output reg ws, output reg din);
    assign pa_en = 1'b1;
    localparam [23:0] HALF = CLK_HZ / (2 * TONE_HZ);
    reg [23:0] tc; reg sq; reg [5:0] bd; reg [4:0] c; reg [15:0] smp;
    wire [15:0] want = gate ? (sq ? AMP : -AMP) : (lvl ? AMP : -AMP);
    wire [15:0] outv = (gate | lvl) ? want : 16'h0000;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin tc <= 0; sq <= 0; bd <= 0; c <= 0; smp <= 0; bck <= 0; ws <= 0; din <= 0; end
        else begin
            if (tc == HALF - 1) begin tc <= 0; sq <= ~sq; end else tc <= tc + 24'd1;
            if (bd == BDIV - 1) begin
                bd <= 0; bck <= ~bck;
                if (bck) begin   // 立ち下がり
                    c <= c + 5'd1;
                    ws <= (c >= 5'd15 && c < 5'd31);                       // c は更新前の値（今のエッジ位置）
                    din <= (c < 5'd16) ? smp[15 - c] : smp[31 - c];
                    if (c == 5'd31) smp <= outv;                            // 次のフレームの標本
                end
            end else bd <= bd + 6'd1;
        end
    end
endmodule
