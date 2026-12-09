// io_test_top_v0.3.sv  版: 0.2（v0.1 から: fm11_kbd v0.3 の inj 入力を追加）
// io_test_top_v0.1.sv  版: 0.1  作成: 2026-12-06  ライセンス: MIT
// キーボード + i8251（TX→RX ループバック可）の単体試験用トップ。UART は 1 ビット = 10 クロックに短縮。
module io_test_top (
    input wire clk, input wire rst_n, input wire kbd_rx, input wire main_mode, input wire e4b0, input wire ed_rd, input wire fd01_rd, input wire inj,
    output wire k_v, output wire [7:0] k_ec, output wire [7:0] k_ed, output wire k_e4set, output wire [7:0] d00, output wire [7:0] d01, output wire kbd_irq, output wire brk_set,
    input wire s_cs, input wire s_a0, input wire s_we, input wire s_re, input wire [7:0] s_din, output wire [7:0] s_dout, input wire loop, input wire ext_rx, output wire s_txd, output wire irq_rx, output wire irq_tx);
    fm11_kbd #(.DEPTH_LOG2(5), .DEL_AS_BS(1), .BRK_BYTE(9'h01C), .TICK_CLKS(5000), .TMO_CLKS_D(200)) k(.clk(clk), .rst_n(rst_n), .rx(kbd_rx), .div(16'd9), .main_mode(main_mode), .e4b0(e4b0), .ed_rd(ed_rd), .fd01_rd(fd01_rd), .inj(inj),
        .k_v(k_v), .k_ec(k_ec), .k_ed(k_ed), .k_e4set(k_e4set), .d00(d00), .d01(d01), .kbd_irq(kbd_irq), .brk_set(brk_set));
    i8251 s(.clk(clk), .rst_n(rst_n), .div(16'd9), .cs(s_cs), .a0(s_a0), .we(s_we), .re(s_re), .din(s_din), .dout(s_dout), .rxd(loop ? s_txd : ext_rx), .txd(s_txd), .irq_rx(irq_rx), .irq_tx(irq_tx));
endmodule
