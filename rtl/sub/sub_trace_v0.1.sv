// sub_trace_v0.1.sv  版: 0.1  作成: 2026-12-11  ライセンス: MIT
// sub CPU のバス・サイクルを直近 128 件記録する追跡回路（観測のみ。設計: docs/FM11AD2P_subtrace_design_v0.1.md）。
// 記録するのは `ce` が 1 のクロック。1 件 = {rw, vma, pf, trig, gap[3:0], addr[15:0], data[7:0]}（data は読みなら CPU が受け取る値、書きなら出す値）。
// 凍結: armed（PC >= $8000 を一度見た後）で PC < $8000 になったら、その件に trig を付け、あと 8 件を記録して凍結する。tr_frz でも凍結する。凍結は rst_n で解除。
// メモリは 128x32 の BSRAM。書き込みと同じ番地を同じクロックで読まない（UG285 §3.3 注[1]）。読み出し（tr_a → tr_q）は 1 クロック遅れ。
module sub_trace (
    input  wire clk, input wire rst_n,
    input  wire ce, input wire cpu_rst_n,
    input  wire [15:0] pc, input wire [15:0] addr, input wire rw, input wire vma, input wire [7:0] din, input wire [7:0] dout, input wire pf,
    input  wire tr_frz, input wire [6:0] tr_a, output reg [31:0] tr_q, output wire [6:0] tr_wp);
    reg [31:0] mem [0:127];
    reg [6:0] wp; reg frozen, armed, trigd; reg [3:0] post; reg [5:0] cnt;
    assign tr_wp = wp;   // 凍結後は最も古い件の番地
    wire wr = ce && !frozen;
    wire trig_now = !trigd && armed && !pc[15] && cpu_rst_n;
    wire [3:0] gap = cnt[5:2];
    wire [31:0] ent = {rw, vma, pf, trig_now, gap, addr, rw ? din : dout};
    always @(posedge clk) begin
        if (wr) mem[wp] <= ent;
        if (!(wr && wp == tr_a)) tr_q <= mem[tr_a];
    end
    always @(posedge clk) begin
        if (!rst_n) begin wp <= 0; frozen <= 0; armed <= 0; trigd <= 0; post <= 0; cnt <= 0; end
        else begin
            if (tr_frz) frozen <= 1;
            if (ce) cnt <= 0; else if (cnt != 6'd63) cnt <= cnt + 6'd1;
            if (!cpu_rst_n) armed <= 0;
            if (wr) begin
                wp <= wp + 7'd1;
                if (cpu_rst_n && pc[15]) armed <= 1;
                if (trig_now) begin trigd <= 1; post <= 4'd8; end
                else if (trigd) begin
                    if (post == 4'd1) frozen <= 1;
                    post <= post - 4'd1;
                end
            end
        end
    end
endmodule
