// fm11_kbd_v0.6.sv  版: 0.6（v0.5 から: 受信バイト 0xFA を「sub バス追跡ダンプ要求」tr_req に出す。キー変換には渡さない）
// fm11_kbd_v0.5.sv  版: 0.5（v0.4 から: 受信バイト 0xFC を「行バッファ ダンプ要求」gb_req に出す。キー変換には渡さない）
// fm11_kbd_v0.4.sv  版: 0.4（v0.3 から: 受信バイト 0xFD を「画面ダンプ要求」として scr_req に出し、キー変換には渡さない）
// fm11_kbd_v0.3.sv  版: 0.3（v0.2 から: 受信バイトを kbd_decode（ESC シーケンス・生コード 0xFE hi lo）で変換してから FIFO へ。TMO_CLKS 追加）
// fm11_kbd_v0.2.sv  版: 0.2（v0.1 から: inj 入力を追加。サブ ROM が $AFE0 を初めて書いたとき、エミュレータ SubCpu.cpp SetIoByte(0xAFE0) 同様にキーコード 0x0050（キーボード電源投入 OK）をキューに入れる。無いとサブ ROM の起動待ちが時間切れになり SUB-SYSTEM Error #7 になる）
// fm11_kbd_v0.1.sv  版: 0.1  作成: 2026-12-06  ライセンス: MIT
// キーボード（USB シリアル → ASCII → キーコード FIFO → サブ/メインへの引き渡し）。設計: docs/FM11AD2P_keyboard_uart_design_v0.2.md
// エミュレータ SubCpu.cpp の GetKeyCode / SetKeyCode に準拠。FIFO が満杯なら新しいキーを捨てる。
//  受信バイト: 0x00-0x7E = そのまま、0x7F = DEL_AS_BS ? 0x0008 : 0x0114、BRK_BYTE（9 ビット。0x100 以上 = なし）= 0x0201、0x80 以上 = 捨てる。
//  取り出し（get）: 16.6 ms ごと / $AFED の読み出し後 / $FD01 の読み出し後に評価する。
module fm11_kbd #(parameter DEPTH_LOG2 = 5, parameter DEL_AS_BS = 1, parameter [8:0] BRK_BYTE = 9'h100, parameter TICK_CLKS = 900000, parameter TMO_CLKS_D = 2700000) (
    input  wire clk, input wire rst_n, input wire rx, input wire [15:0] div,
    input  wire main_mode,                    // $FD02 bit7
    input  wire e4b0,                         // サブの $AFE4 bit0（前のキーをサブが読み終えたか: 0 = 読み終えた）
    input  wire ed_rd, input wire fd01_rd, input wire inj,    // サブの $AFED 読み出し / メインの $FD01 読み出し（1 クロックのパルス）
    output reg  k_v, output reg [7:0] k_ec, output reg [7:0] k_ed, output reg k_e4set,   // サブ側へ: k_v で $AFEC/$AFED を更新、k_e4set で $AFE4 bit0 を立てる
    output reg  [7:0] d00, output reg [7:0] d01, output reg kbd_irq,                    // メイン側: $FD00/$FD01、$FD03 bit6
    output reg  brk_set, output wire rx_v, output wire scr_req, output wire gb_req, output wire tr_req);                     // $FD04 bit1 を立てる（1 クロックのパルス）
    wire [7:0] rb; wire rv, rperr, rferr; assign rx_v = rv; assign scr_req = rv & (rb == 8'hFD); assign gb_req = rv & (rb == 8'hFC); assign tr_req = rv & (rb == 8'hFA);
    uart_rx u(.clk(clk), .rst_n(rst_n), .rx(rx), .div(div), .dl(2'd3), .pen(1'b0), .podd(1'b0), .data(rb), .valid(rv), .perr(rperr), .ferr(rferr));
    localparam N = 1 << DEPTH_LOG2;
    reg [15:0] fifo [0:N-1]; reg [DEPTH_LOG2:0] wp, rp; wire empty = (wp == rp); wire full = ((wp - rp) == N);
    wire [15:0] head = fifo[rp[DEPTH_LOG2-1:0]];
    // ---- 変換と投入 ----
    wire dv; wire [15:0] kc;
    kbd_decode #(.DEL_AS_BS(DEL_AS_BS), .TMO_CLKS(TMO_CLKS_D), .BRK_BYTE(BRK_BYTE)) u_dec(.clk(clk), .rst_n(rst_n), .rb(rb), .rv(rv & (rb != 8'hFD && rb != 8'hFC && rb != 8'hFA)), .dv(dv), .dc(kc));
    reg [19:0] tcnt; reg go; wire tick = (tcnt >= TICK_CLKS - 1);
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin wp <= 0; rp <= 0; k_v <= 0; k_ec <= 0; k_ed <= 0; k_e4set <= 0; d00 <= 0; d01 <= 0; kbd_irq <= 0; brk_set <= 0; tcnt <= 0; go <= 0; end
        else begin
            k_v <= 0; k_e4set <= 0; brk_set <= 0;
            if (inj && !full) begin fifo[wp[DEPTH_LOG2-1:0]] <= 16'h0050; wp <= wp + 1'b1; end
            else if (dv && !full) begin fifo[wp[DEPTH_LOG2-1:0]] <= kc; wp <= wp + 1'b1; end
            // トリガ: 周期 / ed_rd / fd01_rd。評価は 1 クロック後（fd01_rd ではフラグを先にクリアする）
            tcnt <= tick ? 20'd0 : tcnt + 20'd1;
            go <= tick | ed_rd | fd01_rd;
            if (fd01_rd) kbd_irq <= 0;
            if (go && !empty) begin   // get
                if (head == 16'h0201) brk_set <= 1;
                if (!(main_mode ? kbd_irq : e4b0)) begin
                    k_v <= 1; k_ec <= head[15:8]; k_ed <= head[7:0];
                    if (main_mode) begin d00 <= (head[15:8] == 8'h00) ? 8'hFE : head[15:8]; d01 <= head[7:0]; kbd_irq <= 1; end
                    else if (!head[9]) k_e4set <= 1;
                    rp <= rp + 1'b1;
                end
            end
        end
    end
endmodule
