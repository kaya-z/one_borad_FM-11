// sdram_ctrl_v0.3.sv  版: 0.3（v0.2 から: モードレジスタをバースト長 8（読み）+ 書き込みは単発（A9 = 1）に変更。単発の読みもバースト（RD オート・プリチャージ）で 1 語目だけ使い、残りを捨てて S_DEAD で待つ。映像用の 8 ワード・バースト読み burst（ワードごとに rvalid）を追加）
// sdram_ctrl_v0.2.sv  版: 0.2（v0.1 から: 32 ビット・ワード・アクセス w32 / be[3:0] / wdata32 / rdata32 を追加。映像（VRAM 3 プレーン）用）
// sdram_ctrl_v0.1.sv  版: 0.1  作成: 2026-12-06  ライセンス: MIT（自作。他の SDRAM コントローラのコードは取り込んでいない）
// Tang Nano 20K（GW2AR-18C）内蔵 SDR SDRAM 用の 1 バイト・アクセス・コントローラ。【SDRAM の幅・行/列ビット数は未確認の仮定: 32 ビット、行 11、列 8、バンク 2 = 8 MB。要確認】
// 方式: アクセスごとに ACT → READ/WRITE（オート・プリチャージ、バースト長 1）。行は開いたままにしない（単純さ優先。1 アクセス約 7 クロック）。
// バイト・アドレス addr[22:0]: [1:0] = バイト・レーン、[9:2] = 列、[20:10] = 行、[22:21] = バンク。
// クライアント側: req をレベルで保持、ack（1 クロックのパルス）で完了（読みなら rdata 有効）。ack を見たら req を下げること（ack の 2 クロック後から次の要求を受ける）。
// 注: 登録した出力（sd_*）は次の立ち上がりで SDRAM に取り込まれる。読み出しデータは RD_SMP（既定 CL+2）クロック後に取り込む。実機では位相に応じて調整する。
`timescale 1ns/1ps
module sdram_ctrl #(
    parameter INIT_CLKS = 10800,   // 電源投入後 200 us（54 MHz）
    parameter REF_CLKS  = 400,     // リフレッシュ間隔（7.4 us @54 MHz。8192 行/64 ms）
    parameter T_RCD = 2, T_RP = 2, T_RFC = 5, T_MRD = 2, CL = 2,
    parameter RD_SMP = CL + 2     // READ コマンドを出した後、データを取り込むまでのクロック数
)(
    input  wire clk, input wire rst_n,
    input  wire req, input wire we, input wire [22:0] addr, input wire [7:0] wdata,
    input  wire burst, output reg rvalid,           // burst = 1: 8 ワードのバースト読み（addr は 8 ワード境界。ワードごとに rvalid + rdata32、最後に ack）
    input  wire w32, input wire [3:0] be, input wire [31:0] wdata32, output reg [31:0] rdata32,   // w32 = 1: 32 ビット・アクセス（addr[1:0] は無視、書き込みは be でバイト選択）
    output reg  ack, output reg [7:0] rdata, output reg ready,
    // SDRAM ピン（dq は分離。トップで三状態にする）
    output wire sd_cke, output reg sd_cs_n, sd_ras_n, sd_cas_n, sd_we_n,
    output reg [1:0] sd_ba, output reg [10:0] sd_a, output reg [3:0] sd_dqm,
    output reg [31:0] sd_dq_o, output reg sd_dq_oe, input wire [31:0] sd_dq_i);

    assign sd_cke = 1'b1;
    localparam [3:0] C_NOP = 4'b0111, C_ACT = 4'b0011, C_RD = 4'b0101, C_WR = 4'b0100, C_PRE = 4'b0010, C_REF = 4'b0001, C_MRS = 4'b0000;
    localparam S_RDB = 9;
    localparam S_INIT = 0, S_RF1 = 1, S_RF2 = 2, S_MRS = 3, S_IDLE = 4, S_CMD = 5, S_RD = 6, S_DEAD = 7, S_WAIT = 8;
    reg [3:0] st, nxt; reg [15:0] cnt; reg [9:0] rcnt; reg ref_due;
    reg l_we; reg [22:0] l_a; reg [7:0] l_d; reg l_burst; reg [3:0] beat; reg l_w32; reg [3:0] l_be; reg [31:0] l_d32;
    wire [1:0] lane = l_a[1:0];
    reg [7:0] rsel;
    always @* case (lane) 2'd0: rsel = sd_dq_i[7:0]; 2'd1: rsel = sd_dq_i[15:8]; 2'd2: rsel = sd_dq_i[23:16]; default: rsel = sd_dq_i[31:24]; endcase
    // コマンドを出して n クロックの間隔を空けてから次の状態へ（間隔 = n + 1 クロック。n >= 1）
    always @(posedge clk) begin
        if (!rst_n) begin
            st <= S_INIT; nxt <= S_INIT; cnt <= INIT_CLKS; rcnt <= REF_CLKS; ref_due <= 0; ready <= 0; ack <= 0; rdata <= 0;
            {sd_cs_n, sd_ras_n, sd_cas_n, sd_we_n} <= C_NOP; sd_ba <= 0; sd_a <= 0; sd_dqm <= 4'hF; sd_dq_o <= 0; sd_dq_oe <= 0;
            l_we <= 0; l_a <= 0; l_d <= 0; l_w32 <= 0; l_burst <= 0; beat <= 0; rvalid <= 0; l_be <= 0; l_d32 <= 0; rdata32 <= 0;
        end else begin
            {sd_cs_n, sd_ras_n, sd_cas_n, sd_we_n} <= C_NOP; ack <= 0; sd_dq_oe <= 0; sd_dqm <= 4'h0; rvalid <= 0;
            if (rcnt == 0) begin rcnt <= REF_CLKS; ref_due <= 1; end else rcnt <= rcnt - 10'd1;
            case (st)
                S_INIT: begin
                    sd_dqm <= 4'hF;
                    if (cnt == 0) begin {sd_cs_n, sd_ras_n, sd_cas_n, sd_we_n} <= C_PRE; sd_a <= 11'h400; st <= S_WAIT; cnt <= T_RP - 1; nxt <= S_RF1; end
                    else cnt <= cnt - 16'd1;
                end
                S_RF1: begin {sd_cs_n, sd_ras_n, sd_cas_n, sd_we_n} <= C_REF; st <= S_WAIT; cnt <= T_RFC - 1; nxt <= S_RF2; end
                S_RF2: begin {sd_cs_n, sd_ras_n, sd_cas_n, sd_we_n} <= C_REF; st <= S_WAIT; cnt <= T_RFC - 1; nxt <= S_MRS; end
                S_MRS: begin   // BL = 1、シーケンシャル、CL = 2（A[6:4] = CL）
                    {sd_cs_n, sd_ras_n, sd_cas_n, sd_we_n} <= C_MRS; sd_ba <= 2'b00; sd_a <= {1'b0, 1'b1, 2'b00, CL[2:0], 1'b0, 3'b011};   // A9 = 1（書き込みは単発）、CL、BL = 8（A[2:0] = 011）
                    st <= S_WAIT; cnt <= T_MRD - 1; nxt <= S_IDLE; ready <= 1; ref_due <= 0; rcnt <= REF_CLKS;
                end
                S_WAIT: begin if (cnt <= 1) st <= nxt; else cnt <= cnt - 16'd1; end
                S_IDLE: begin
                    if (ref_due) begin {sd_cs_n, sd_ras_n, sd_cas_n, sd_we_n} <= C_REF; ref_due <= 0; st <= S_WAIT; cnt <= T_RFC - 1; nxt <= S_IDLE; end
                    else if (req) begin
                        l_we <= we; l_a <= addr; l_d <= wdata; l_w32 <= w32; l_burst <= burst; l_be <= be; l_d32 <= wdata32;
                        {sd_cs_n, sd_ras_n, sd_cas_n, sd_we_n} <= C_ACT; sd_ba <= addr[22:21]; sd_a <= addr[20:10];
                        st <= S_WAIT; cnt <= T_RCD - 1; nxt <= S_CMD;
                    end
                end
                S_CMD: begin
                    sd_ba <= l_a[22:21]; sd_a <= {3'b100, l_a[9:2]};   // A10 = 1: オート・プリチャージ
                    if (l_we) begin
                        {sd_cs_n, sd_ras_n, sd_cas_n, sd_we_n} <= C_WR; sd_dq_o <= l_w32 ? l_d32 : {4{l_d}}; sd_dq_oe <= 1; sd_dqm <= l_w32 ? ~l_be : ~(4'b0001 << lane);
                        ack <= 1; st <= S_DEAD; cnt <= 4;
                    end else begin
                        {sd_cs_n, sd_ras_n, sd_cas_n, sd_we_n} <= C_RD; cnt <= RD_SMP - 1; beat <= 0;
                        st <= l_burst ? S_RDB : S_RD;
                    end
                end
                S_RDB: begin
                    if (cnt == 0) begin
                        rdata32 <= sd_dq_i; rvalid <= 1; beat <= beat + 4'd1;
                        if (beat == 4'd7) begin ack <= 1; st <= S_DEAD; cnt <= 3; end
                    end else cnt <= cnt - 16'd1;
                end
                S_RD: begin
                    if (cnt == 0) begin rdata <= rsel; rdata32 <= sd_dq_i; ack <= 1; st <= S_DEAD; cnt <= 9; end else cnt <= cnt - 16'd1;   // 残り 7 語のバースト + tRP を待つ
                end
                S_DEAD: begin if (cnt <= 1) st <= S_IDLE; else cnt <= cnt - 16'd1; end
                default: st <= S_IDLE;
            endcase
        end
    end
endmodule
