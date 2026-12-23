// tv80s_cen_stub_v0.1.v  版: 0.1  作成: 2026-12-19  ライセンス: MIT
// 試験専用: TV80（hutch31/tv80、別リポジトリで取得できない環境用）の代わりに、何もしない Z80 を置く。バス信号は全て非アクティブ。
// OS-9 の試験では Z80 を使わない（リセット解除前に動かさない）。Z80 の SDRAM 要求が出ないので、調停の競合は実機より少し軽くなる（未確認の差）。
module tv80s_cen #(parameter Mode = 0, parameter T2Write = 1, parameter IOWait = 1)(
    input wire reset_n, input wire clk, input wire cen_i, input wire upd_i, input wire wait_n, input wire int_n, input wire nmi_n, input wire busrq_n,
    output wire m1_n, output wire mreq_n, output wire iorq_n, output wire rd_n, output wire wr_n, output wire rfsh_n, output wire halt_n, output wire busak_n,
    output wire [15:0] A, input wire [7:0] di, output wire [7:0] dout);
    assign m1_n = 1'b1; assign mreq_n = 1'b1; assign iorq_n = 1'b1; assign rd_n = 1'b1; assign wr_n = 1'b1; assign rfsh_n = 1'b1;
    assign halt_n = 1'b1; assign busak_n = 1'b1; assign A = 16'h0; assign dout = 8'h0;
endmodule
