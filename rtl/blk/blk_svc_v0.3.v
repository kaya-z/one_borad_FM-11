// blk_svc_v0.3.v  版: 0.3（v0.2 から: blk の 2 つの同期読み出し（blk_q・wr_data）を、同じクロックで同じ番地へ書くときだけ止める。根拠: Gowin UG285-1.3.7E §3.3 注[1]「同じ番地への読み出しと書き込みを同時に行ってはならない」。合成の rw_check（SUG550 表 5-36）は読み出し値を補うだけで、書き込みは保証しない。docs/FM11AD2P_sdram_timing_verify_v0.2.md §6）
// blk_svc_v0.2.v 版0.2（v0.1 から: dbg_st 出力追加）
// blk_svc_v0.1.v  版: 0.1  作成: 2026-12-06  ライセンス: MIT
// ブロック・サービス（docs/FM11AD2P_fdc_dmac_sd_design_v0.3.md §2）。
// 要求: (file, offset, len<=1024, wr) をエクステント表で SD ブロック(512 B)へ直し、既存 sd_spi のブロック操作で読み書きする。
//   読み: 該当ブロックを読み、バイトを外部バッファ(buf_*)へ複写。
//   書き: ブロック全体を覆わなければ先に読んで(RMW)、外部バッファのバイトを重ね、書き戻す（ライトスルー）。
//   直前に触ったブロック 1 つを内部 512 B にキャッシュ（LBA 一致のみ）。
// 外部バッファ: buf_addr（10 ビット）、buf_we/buf_wdata、buf_rdata は buf_addr の 1 クロック後に有効（同期 RAM）。
// sd_spi: op_*/rd_*/wr_*（既存 emulator/Fm11gtk/fpga/rtl/sd_spi.v と同じ。wr_data は wr_idx の後に有効、ここでは同期 RAM で 1 クロック）。
`timescale 1ns/1ps
module blk_svc (
    input  wire clk, input wire rst_n,
    input  wire req_valid, input wire [1:0] req_file, input wire [31:0] req_offset, input wire [10:0] req_len, input wire req_wr,
    output reg  busy, output reg done, output reg err,
    output reg  [9:0] buf_addr, output reg buf_we, output reg [7:0] buf_wdata, input wire [7:0] buf_rdata,
    output reg  [1:0] lk_file, output reg [2:0] lk_idx,
    input  wire [31:0] lk_lba, input wire [15:0] lk_ns, input wire lk_valid,
    output reg  op_start, output reg op_wr, output reg [31:0] op_blk,
    input  wire sd_ready, input wire op_busy, input wire op_done, input wire op_err,
    input  wire rd_valid, input wire [8:0] rd_idx, input wire [7:0] rd_data,
    input  wire [8:0] wr_idx, output reg [7:0] wr_data, output wire [3:0] dbg_st);
    assign dbg_st = st;

    reg [7:0] blk [0:511];
    reg [8:0] blk_a; reg [7:0] blk_q; reg blk_we; reg [7:0] blk_d;
    always @(posedge clk) begin
        if (rd_valid) blk[rd_idx] <= rd_data;
        else if (blk_we) blk[blk_a] <= blk_d;
        // 同番地への書き込みと同時に読まない（UG285 §3.3 注[1]）
        if (!((rd_valid && rd_idx == blk_a) || (!rd_valid && blk_we))) blk_q <= blk[blk_a];
        if (!((rd_valid && rd_idx == wr_idx) || (!rd_valid && blk_we && blk_a == wr_idx))) wr_data <= blk[wr_idx];
    end

    reg cache_v; reg [31:0] cache_lba;
    reg [1:0] f; reg wr; reg [31:0] off; reg [10:0] len, pos;
    reg [31:0] rem; reg [31:0] lba_t; reg [10:0] k, n_this;
    wire [31:0] cur = off + {21'd0, pos};
    wire [8:0] bi = cur[8:0];
    wire [10:0] left = len - pos;
    wire [10:0] room = 11'd512 - {2'd0, bi};
    localparam S_IDLE=0, S_MAP=1, S_EXT=2, S_BLK=3, S_RD=4, S_C0=5, S_C1=6, S_C2=7, S_C3=8, S_WR=9, S_WW=10, S_END=11, S_ADV=12;
    reg [3:0] st;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin st <= S_IDLE; busy <= 0; done <= 0; err <= 0; op_start <= 0; buf_we <= 0; blk_we <= 0; cache_v <= 0;
            lk_file <= 0; lk_idx <= 0; op_wr <= 0; op_blk <= 0; buf_addr <= 0; buf_wdata <= 0; blk_a <= 0; blk_d <= 0;
            f <= 0; wr <= 0; off <= 0; len <= 0; pos <= 0; rem <= 0; lba_t <= 0; k <= 0; n_this <= 0; cache_lba <= 0; end
        else begin
            done <= 0; op_start <= 0; buf_we <= 0; blk_we <= 0;
            case (st)
            S_IDLE: if (req_valid) begin
                f <= req_file; wr <= req_wr; off <= req_offset; len <= req_len; pos <= 0; busy <= 1; err <= 0;
                st <= (req_len == 0) ? S_END : S_MAP; end
            S_MAP: begin rem <= cur >> 9; lk_file <= f; lk_idx <= 0; st <= S_EXT; n_this <= (left < room) ? left : room; end
            S_EXT: begin   // lk_* は組み合わせ。lk_idx を進めながら探索
                if (!lk_valid) begin err <= 1; st <= S_END; end
                else if (rem < {16'd0, lk_ns}) begin lba_t <= lk_lba + rem; st <= S_BLK; end
                else begin
                    rem <= rem - {16'd0, lk_ns};
                    if (lk_idx == 3'd7) begin err <= 1; st <= S_END; end else lk_idx <= lk_idx + 3'd1;
                end
            end
            S_BLK: begin
                k <= 0;
                if (wr && bi == 0 && left >= 11'd512) begin cache_v <= 0; st <= S_C0; end       // 全面上書き: 読まない
                else if (cache_v && cache_lba == lba_t) begin if (wr) cache_v <= 0; st <= S_C0; end
                else if (!sd_ready) begin err <= 1; st <= S_END; end        // カード未準備
                else begin cache_v <= 0; op_blk <= lba_t; op_wr <= 0; op_start <= 1; st <= S_RD; end
            end
            S_RD: if (op_done) begin
                if (op_err) begin err <= 1; st <= S_END; end
                else begin cache_v <= 1; cache_lba <= lba_t; st <= S_C0; end
            end
            S_C0: if (k == n_this) st <= wr ? S_WR : S_ADV;
                  else begin
                      if (wr) buf_addr <= pos[9:0] + k[9:0]; else blk_a <= bi + k[8:0];
                      st <= S_C1; end
            S_C1: st <= S_C2;
            S_C2: begin
                if (wr) begin blk_a <= bi + k[8:0]; blk_d <= buf_rdata; blk_we <= 1; end
                else begin buf_addr <= pos[9:0] + k[9:0]; buf_wdata <= blk_q; buf_we <= 1; end
                st <= S_C3; end
            S_C3: begin k <= k + 11'd1; st <= S_C0; end
            S_WR: if (!sd_ready) begin err <= 1; st <= S_END; end
                  else begin op_blk <= lba_t; op_wr <= 1; op_start <= 1; st <= S_WW; end
            S_WW: if (op_done) begin
                if (op_err) begin err <= 1; st <= S_END; end
                else begin cache_v <= 1; cache_lba <= lba_t; st <= S_ADV; end
            end
            S_ADV: begin
                pos <= pos + n_this;
                if (pos + n_this >= len) st <= S_END; else st <= S_MAP;
            end
            S_END: begin done <= 1; busy <= 0; st <= S_IDLE; end
            default: st <= S_IDLE;
            endcase
        end
    end
endmodule
