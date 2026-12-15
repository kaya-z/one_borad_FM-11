// ptm6840_v0.3.sv  版: 0.3（v0.2 から: 割り込みフラグの解除を MC6840 データシート p.8 どおりに。「ステータスを読んだ時にそのフラグが立っていた」タイマだけ、カウンタ上位の読み出しで消す。v0.2 はステータスを読んだ後なら、後から立ったフラグも、下位の読み出しでも消していた（割り込みの取りこぼし）。作成: 2026-12-14）
// ptm6840_v0.2.sv  版: 0.2（v0.1 から: MC6840 データシート（docs/MC6840 ...pdf p.8-12）と照合して出力波形を修正: 単発モードは初期化後 High・時間切れで Low・カウンタは周期的に回り続ける、8 ビット×2 の出力は M が 0 になった次のクロックで High、L = 0 は 16 ビット動作）  作成: 2026-12-06  ライセンス: MIT（自作。データシートは docs/ に有り照合済み（v0.2））
// MC6840 相当のプログラマブル・タイマ（FM-11 メイン基板 $FD38-$FD3F）。ゲートは常に許可（固定電位の仮定）。
// 実装: 3 本の 16 ビット・ダウンカウンタ（連続 / 単発、16 ビット / 8 ビット×2）、CR3 の 1/8 分周、ステータスとクリア手順（ステータス読み出し → カウンタ読み出し）。
// 未実装: 周波数比較・パルス幅比較モード（連続モードとして動かす）。
// 外部クロック C1=C2=C3 は SYSCLK_HZ から CLK_C_HZ（19.2 kHz）を位相累積器で作る。E クロックは e_tick（E サイクルごとに 1 クロック幅）。
// バス: 1 サイクルにつき we または re を 1 クロック幅で与える。dout は rs に対して組み合わせ（re の同クロックで読む）。
`timescale 1ns/1ps
module ptm6840 #(parameter SYSCLK_HZ = 54_000_000, parameter CLK_C_HZ = 19200)(
    input  wire clk, input wire rst_n,
    input  wire e_tick,
    input  wire we, input wire re, input wire [2:0] rs, input wire [7:0] din, output reg [7:0] dout,
    output wire irq, output wire [2:0] o);

    reg [7:0] cr1, cr2, cr3;
    reg [15:0] lat [0:2]; reg [15:0] cnt [0:2];
    reg [2:0] flag; reg [2:0] outq; reg [2:0] run; reg [2:0] os_arm;
    reg [7:0] msb_buf, lsb_buf; reg [2:0] s_seen;   // v0.3: ステータスを読んだ時に立っていたフラグ（タイマごと）
    reg [2:0] pre3; reg [31:0] acc; reg c_tick;

    wire [7:0] crs [0:2]; assign crs[0] = cr1; assign crs[1] = cr2; assign crs[2] = cr3;
    wire [2:0] irqen = {cr3[6], cr2[6], cr1[6]};
    assign irq = |(flag & irqen);
    assign o = outq & {cr3[7], cr2[7], cr1[7]};

    // 読み出し（組み合わせ）
    always @* begin
        dout = 8'h00;
        case (rs)
            3'd1: dout = {irq, 4'd0, flag[2], flag[1], flag[0]};
            3'd2: dout = cnt[0][15:8]; 3'd3: dout = lsb_buf;
            3'd4: dout = cnt[1][15:8]; 3'd5: dout = lsb_buf;
            3'd6: dout = cnt[2][15:8]; 3'd7: dout = lsb_buf;
            default: dout = 8'h00;
        endcase
    end

    wire reset_hold = cr1[0];
    integer i;
    reg tk [0:2]; reg [2:0] tkv;
    // ティック（タイマごと: CR bit1 = 1 で E、0 で外部 C。タイマ 3 は CR3 bit0 で外部を 1/8）
    always @* begin
        tkv[0] = cr1[1] ? e_tick : c_tick;
        tkv[1] = cr2[1] ? e_tick : c_tick;
        tkv[2] = cr3[1] ? e_tick : (c_tick & (~cr3[0] | (pre3 == 3'd7)));
    end

    always @(posedge clk) begin
        if (!rst_n) begin
            cr1 <= 8'h01; cr2 <= 0; cr3 <= 0; flag <= 0; outq <= 0; run <= 0; os_arm <= 0; msb_buf <= 0; lsb_buf <= 0; s_seen <= 0; pre3 <= 0; acc <= 0; c_tick <= 0;
            for (i = 0; i < 3; i = i + 1) begin lat[i] <= 16'hFFFF; cnt[i] <= 16'hFFFF; end
        end else begin
            // 外部クロックの生成
            c_tick <= 0;
            if (acc + CLK_C_HZ >= SYSCLK_HZ) begin acc <= acc + CLK_C_HZ - SYSCLK_HZ; c_tick <= 1; end else acc <= acc + CLK_C_HZ;
            if (c_tick) pre3 <= pre3 + 3'd1;
            // カウント（データシート Table 5/6、Figure 10 準拠）
            for (i = 0; i < 3; i = i + 1) begin
                if (!reset_hold && run[i] && tkv[i]) begin
                    if (crs[i][2] && lat[i][7:0] != 8'd0) begin   // 8 ビット × 2（L != 0）: 周期 (L+1)(M+1)、出力は M が 0 になった次のクロックで High、時間切れで Low
                        if (cnt[i][7:0] == 8'd0) begin
                            if (cnt[i][15:8] == 8'd0) begin cnt[i] <= lat[i]; flag[i] <= 1; outq[i] <= 0; if (crs[i][5] & ~crs[i][3]) os_arm[i] <= 0; end
                            else cnt[i] <= {cnt[i][15:8] - 8'd1, lat[i][7:0]};
                        end else begin
                            cnt[i][7:0] <= cnt[i][7:0] - 8'd1;
                            if (cnt[i][15:8] == 8'd0) outq[i] <= (crs[i][5] & ~crs[i][3]) ? os_arm[i] : 1'b1;
                        end
                    end else if (crs[i][2]) begin                  // 8 ビット × 2 で L = 0: M + 1 クロックの 16 ビット動作（M の上位バイトだけ数える）
                        if (cnt[i][15:8] == 8'd0) begin
                            cnt[i] <= lat[i]; flag[i] <= 1;
                            if (crs[i][5] & ~crs[i][3]) begin outq[i] <= 0; os_arm[i] <= 0; end else outq[i] <= ~outq[i];
                        end else cnt[i][15:8] <= cnt[i][15:8] - 8'd1;
                    end else begin                                 // 16 ビット
                        if (cnt[i] == 16'd0) begin
                            cnt[i] <= lat[i]; flag[i] <= 1;
                            if (crs[i][5] & ~crs[i][3]) begin outq[i] <= 0; os_arm[i] <= 0; end else outq[i] <= ~outq[i];
                        end else begin
                            cnt[i] <= cnt[i] - 16'd1;
                            if (crs[i][5] & ~crs[i][3] & os_arm[i]) outq[i] <= 1'b1;   // 単発: 初期化後の最初のクロックで High、時間切れで Low
                        end
                    end
                end
            end
            // リセット保持中: カウンタ = ラッチ、出力 0、フラグ 0、停止
            if (reset_hold) begin for (i = 0; i < 3; i = i + 1) begin cnt[i] <= lat[i]; end flag <= 0; s_seen <= 0; outq <= 0; run <= 3'b111; os_arm <= 3'b111; end
            // バス読み出し（副作用）
            if (re) begin
                case (rs)
                    3'd1: s_seen <= s_seen | flag;   // v0.3: 読んだ時点で立っているフラグだけ覚える（データシート p.8）
                    3'd2, 3'd4, 3'd6: begin
                        lsb_buf <= (rs == 3'd2) ? cnt[0][7:0] : (rs == 3'd4) ? cnt[1][7:0] : cnt[2][7:0];
                        if (s_seen[(rs >> 1) - 1]) begin flag[(rs >> 1) - 1] <= 0; s_seen[(rs >> 1) - 1] <= 0; end   // Read Timer Counter（上位）
                    end
                    // v0.3: 下位（LSB バッファ）の読み出しでは消さない
                    default: ;
                endcase
            end
            // バス書き込み
            if (we) begin
                case (rs)
                    3'd0: begin if (cr2[0]) cr1 <= din; else cr3 <= din; end
                    3'd1: cr2 <= din;
                    3'd2, 3'd4, 3'd6: msb_buf <= din;
                    3'd3, 3'd5, 3'd7: begin
                        lat[(rs >> 1) - 1] <= {msb_buf, din}; flag[(rs >> 1) - 1] <= 0; s_seen[(rs >> 1) - 1] <= 0; run[(rs >> 1) - 1] <= 1;
                        if (!crs[(rs >> 1) - 1][4]) begin cnt[(rs >> 1) - 1] <= {msb_buf, din}; outq[(rs >> 1) - 1] <= 0; os_arm[(rs >> 1) - 1] <= 1; end
                    end
                    default: ;
                endcase
            end
        end
    end
endmodule
