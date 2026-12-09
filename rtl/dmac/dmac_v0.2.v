// dmac_v0.2.v  版: 0.2（v0.1 から: デバッグ出力 dbg[31:0] = {ch1 ctl, ch1 カウント上位/下位, {st, ch, halted, busy, m_req}}。機能は同じ）
// dmac_v0.1.v  版: 0.1  作成: 2026-12-06  ライセンス: MIT
// FM-11 の DMAC（HD46504 / MC6844 互換、4 チャネル）。レジスタと動作はエミュレータ MainCpu.cpp の Fm11DMA と I/O（$FD40-$FD57、$FD94-$FD97）に合わせる。
//  $FD40+4n/+1: アドレス上位/下位、+2/+3: バイトカウント上位/下位、$FD50+n: 制御（bit0 方向 0=IO→メモリ/1=メモリ→IO、bit2 T/H、bit3 アドレス減算、
//  bit6 B/R、bit7 DE）、$FD54/$FD55/$FD56: 優先/割り込み制御/データチェーン、$FD57: NMI 要因、$FD94+n: バンク（A19-A16）。
//  読み出し: $FD50-$FD53 を読むと値を返したあと DE（bit7）と割り込みフラグ（$FD55 bit7、irq）を消す。$FD57 への書き込みも割り込みフラグを消す。
//  転送: dreq[n] が立ち、カウント != 0 なら halt_req（CPU の HALT）を出し、halt_ack（BA&BS）後に 1 バイトを転送する。
//   IO→メモリ: dack_rd[n] でデバイスの dev_rdata を取り込み、メモリへ書く。メモリ→IO: メモリを読み、dack_wr[n] と dev_wdata で渡す。
//   T/H=1（バースト）: dreq が続く間、最後のバイトから HOLD_CLKS の間は halt_req を保持する。T/H=0（サイクルスチール）: 1 バイトごとに解放。
//  優先: 小さいチャネル番号が先（$FD54 は保持のみ）。カウント 0 に達したら DE=1、$FD55[n]=1 なら割り込みフラグ。途中で止まったら B/R=1。
`timescale 1ns/1ps
module dmac #(parameter HOLD_CLKS = 2048)(
    input  wire clk, input wire rst_n,
    input  wire cs, input wire we, input wire re, input wire [7:0] addr, input wire [7:0] din, output reg [7:0] dout,   // addr = AB7..AB0（ページ $FD 内）
    input  wire [3:0] dreq, output reg [3:0] dack_rd, output reg [3:0] dack_wr, input wire [31:0] dev_rdata, output reg [7:0] dev_wdata,
    output wire halt_req, input wire halt_ack,
    output reg m_req, output reg m_we, output reg [19:0] m_addr, output reg [7:0] m_wdata, input wire m_ack, input wire [7:0] m_rdata,
    output wire irq2, output reg busy, output wire [31:0] dbg);

    reg [7:0] a_h [0:3]; reg [7:0] a_l [0:3]; reg [7:0] c_h [0:3]; reg [7:0] c_l [0:3]; reg [7:0] ctl [0:3]; reg [3:0] bank [0:3];
    reg [7:0] r54, r55, r56, r57;
    assign irq2 = r55[7];
    wire sel_a  = (addr >= 8'h40) && (addr <= 8'h4F); wire [1:0] ca = addr[3:2]; wire [1:0] fa = addr[1:0];
    wire sel_c  = (addr >= 8'h50) && (addr <= 8'h53);
    wire sel_b  = (addr >= 8'h94) && (addr <= 8'h97);
    // ---- レジスタ読み出し ----
    always @* begin
        dout = 8'h00;
        if (sel_a) case (fa) 2'd0: dout = a_h[ca]; 2'd1: dout = a_l[ca]; 2'd2: dout = c_h[ca]; default: dout = c_l[ca]; endcase
        else if (sel_c) dout = ctl[addr[1:0]];
        else if (sel_b) dout = {4'd0, bank[addr[1:0]]};
        else case (addr) 8'h54: dout = r54; 8'h55: dout = r55; 8'h56: dout = r56; 8'h57: dout = r57; default: ; endcase
    end
    // ---- 転送 FSM ----
    localparam S_IDLE = 0, S_ACK = 1, S_RDEV = 2, S_MEMW = 3, S_MEMR = 4, S_WDEV = 5, S_UPD = 6;
    reg [2:0] st; reg [1:0] ch; reg halted; reg [15:0] hold; reg [7:0] tmp;
    wire [3:0] want = dreq & {(c_h[3] | c_l[3]) != 0, (c_h[2] | c_l[2]) != 0, (c_h[1] | c_l[1]) != 0, (c_h[0] | c_l[0]) != 0};
    wire [1:0] pick = want[0] ? 2'd0 : want[1] ? 2'd1 : want[2] ? 2'd2 : 2'd3;
    assign halt_req = (|want) | halted;
    assign dbg = {ctl[1], c_h[1], c_l[1], st, ch, halted, busy, m_req};
    wire [15:0] cnt = {c_h[ch], c_l[ch]};
    wire [15:0] ad  = {a_h[ch], a_l[ch]};
    wire dir = ctl[ch][0]; wire th = ctl[ch][2]; wire dec = ctl[ch][3];
    wire [19:0] full = {bank[ch], ad};
    integer q;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            st <= S_IDLE; ch <= 0; halted <= 0; hold <= 0; m_req <= 0; m_we <= 0; m_addr <= 0; m_wdata <= 0; dack_rd <= 0; dack_wr <= 0; dev_wdata <= 0;
            tmp <= 0; busy <= 0; r54 <= 0; r55 <= 0; r56 <= 0; r57 <= 0;
            for (q = 0; q < 4; q = q + 1) begin a_h[q] <= 0; a_l[q] <= 0; c_h[q] <= 0; c_l[q] <= 0; ctl[q] <= 0; bank[q] <= 0; end
        end else begin
            dack_rd <= 0; dack_wr <= 0;
            // ---- CPU からのレジスタ書き込み・読み出し副作用（転送中の同一チャネルへの書き込みは想定しない）----
            if (cs & we) begin
                if (sel_a) case (fa) 2'd0: a_h[ca] <= din; 2'd1: a_l[ca] <= din; 2'd2: c_h[ca] <= din; default: c_l[ca] <= din; endcase
                else if (sel_c) ctl[addr[1:0]] <= din;
                else if (sel_b) bank[addr[1:0]] <= din[3:0];
                else case (addr) 8'h54: r54 <= din; 8'h55: r55 <= {r55[7], din[6:0]}; 8'h56: r56 <= din; 8'h57: begin r55[7] <= 0; r57[6] <= 0; end default: ; endcase
            end
            if (cs & re & sel_c) begin ctl[addr[1:0]][7] <= 1'b0; r55[7] <= 1'b0; end
            // ---- 転送 ----
            case (st)
            S_IDLE: begin
                if (|want) begin ch <= pick; halted <= 1; busy <= 1; st <= S_ACK; end
                else if (halted) begin if (hold == 0) begin halted <= 0; busy <= 0; end else hold <= hold - 16'd1; end
            end
            S_ACK: if (halt_ack) begin
                if (!dreq[ch] || cnt == 0) begin st <= S_IDLE; hold <= 0; end    // 取り下げられた（ここでは即解放）
                else if (!dir) begin dack_rd[ch] <= 1; tmp <= dev_rdata[ch*8 +: 8]; st <= S_MEMW; end
                else begin m_req <= 1; m_we <= 0; m_addr <= full; st <= S_MEMR; end
            end
            S_MEMW: begin
                if (!m_req) begin m_req <= 1; m_we <= 1; m_addr <= full; m_wdata <= tmp; end
                else if (m_ack) begin m_req <= 0; st <= S_UPD; end
            end
            S_MEMR: if (m_ack) begin m_req <= 0; tmp <= m_rdata; dev_wdata <= m_rdata; dack_wr[ch] <= 1; st <= S_UPD; end
            S_UPD: begin
                // アドレスとカウントの更新、終了判定
                {a_h[ch], a_l[ch]} <= dec ? ad - 16'd1 : ad + 16'd1;
                {c_h[ch], c_l[ch]} <= cnt - 16'd1;
                if (cnt == 16'd1) begin
                    ctl[ch][7] <= 1'b1; ctl[ch][6] <= 1'b0;
                    if (r55[ch]) r55[7] <= 1'b1;
                end else ctl[ch][6] <= 1'b1;
                st <= S_IDLE; hold <= th ? HOLD_CLKS : 16'd0;
                if (!th) halted <= 0;
            end
            default: st <= S_IDLE;
            endcase
        end
    end
endmodule
