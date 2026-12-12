// fm11_cdc_v0.1.sv  版: 0.1  作成: 2026-12-12  ライセンス: MIT
// クロック乗り換え（CDC）の部品（設計: docs/FM11AD2P_z80bd_async_design_v0.1.md）。
//   cdc_sync  : レベル信号の 2 段同期
//   cdc_pulse : 1 クロックのパルスを、トグルで向こうのクロックへ渡す（間隔は受ける側のクロック 3 つより長いこと）
//   cdc_hs    : 4 相ハンドシェーク（要求 1 件とその結果）。要求のデータは req の間、結果のデータは ack の間、変えない

module cdc_sync #(parameter int W = 1) (
    input  wire         clk,
    input  wire [W-1:0] d,
    output wire [W-1:0] q);
    (* ASYNC_REG = "TRUE" *) logic [W-1:0] s1, s2;
    always_ff @(posedge clk) begin s1 <= d; s2 <= s1; end
    assign q = s2;
endmodule

module cdc_pulse (
    input  wire sclk, input wire srst_n, input wire sp,      // 送る側
    input  wire dclk, input wire drst_n, output logic dp);   // 受ける側（1 クロックのパルス）
    logic t;
    always_ff @(posedge sclk) if (!srst_n) t <= 0; else if (sp) t <= ~t;
    wire ts; logic tq;
    cdc_sync u_s (.clk(dclk), .d(t), .q(ts));
    always_ff @(posedge dclk) begin
        if (!drst_n) begin tq <= ts; dp <= 0; end
        else begin tq <= ts; dp <= ts ^ tq; end
    end
endmodule

module cdc_hs #(parameter int WQ = 8, parameter int WR = 8) (
    // 送る側（要求を出し、結果を受ける）
    input  wire          sclk, input wire srst_n,
    input  wire          s_go,          // s_idle のときだけ有効。s_q を取り込んで要求を出す
    input  wire [WQ-1:0] s_q,
    output wire          s_idle,
    output logic         s_done,        // 1 クロック。s_r が有効
    output logic [WR-1:0] s_r,
    // 受ける側（要求を処理し、結果を返す）
    input  wire          dclk, input wire drst_n,
    output logic         d_valid,       // 1 クロック。d_q は d_done まで有効
    output wire [WQ-1:0] d_q,
    input  wire          d_done,        // 処理の終わり（1 クロック）。d_r を返す
    input  wire [WR-1:0] d_r);
    logic req, ack; logic [WQ-1:0] qreg; logic [WR-1:0] rreg;
    wire ack_s, req_d;
    cdc_sync u_a (.clk(sclk), .d(ack), .q(ack_s));
    cdc_sync u_r (.clk(dclk), .d(req), .q(req_d));
    // 送る側
    assign s_idle = !req && !ack_s;
    always_ff @(posedge sclk) begin
        if (!srst_n) begin req <= 0; s_done <= 0; s_r <= '0; qreg <= '0; end
        else begin
            s_done <= 0;
            if (s_go && s_idle) begin qreg <= s_q; req <= 1; end
            else if (req && ack_s) begin req <= 0; s_r <= rreg; s_done <= 1; end   // rreg は ack を立てる前に決まっている
        end
    end
    // 受ける側
    assign d_q = qreg;                                   // req の間は変わらない
    logic req_dq, busy;
    always_ff @(posedge dclk) begin
        if (!drst_n) begin req_dq <= 0; d_valid <= 0; ack <= 0; busy <= 0; rreg <= '0; end
        else begin
            req_dq <= req_d; d_valid <= 0;
            if (req_d && !req_dq && !ack && !busy) begin d_valid <= 1; busy <= 1; end
            if (busy && d_done) begin rreg <= d_r; ack <= 1; busy <= 0; end
            if (!req_d && ack) ack <= 0;
        end
    end
endmodule
