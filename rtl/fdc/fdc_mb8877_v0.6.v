// fdc_mb8877_v0.6.v  版: 0.6（v0.5 から: ステータス（$FD30）を読むと IRQ を消す（MB8877 の仕様）。v0.5 までは次のコマンドまで消えず、OS-9 で $FD03 bit5 が立ちっぱなしになった。作成: 2026-12-14）
// fdc_mb8877_v0.5.v  版: 0.5（v0.4 から: FAST をパラメータから入力ポートに変更。FM11.CFG の FDC_FAST から設定する。作成: 2026-12-13）
// fdc_mb8877_v0.4.v  版: 0.4（v0.3 から: バッファ rb の同期読み出しを、同じクロックで同じ番地へ書くときだけ止める。根拠: Gowin UG285-1.3.7E §3.3 注[1]「同じ番地への読み出しと書き込みを同時に行ってはならない」。合成の rw_check（SUG550 表 5-36）は読み出し値を補うだけで、書き込みは保証しない。docs/FM11AD2P_sdram_timing_verify_v0.2.md §6）
// fdc_mb8877_v0.3.v  版: 0.3（v0.2 から: デバッグ出力 dbg[23:0] = {st, drq, irq, busy_blk, status, lost[7:0]}。機能は同じ）
// fdc_mb8877_v0.2.v  版: 0.2（v0.1 から: $FD34/$FD35 を書いた値のまま読めるようにした（ブート ROM は $FD34 を読み-変更-書きする。0 が返ると密度ビット bit6 が落ち、Record Not Found で IPL が停止した）。$FD36 = $C0 | RDY1,RDY0 を追加。エミュレータ MainCpu.cpp の読み出しに準拠）
// fdc_mb8877_v0.1.v  版: 0.1  作成: 2026-12-06  ライセンス: MIT
// FM-11 標準 FDC（MB8877 相当）のコマンド・レベル・モデル $FD30-$FD37（docs/FM11AD2P_fdc_dmac_sd_design_v0.2.md §3、v0.3 §3）。
// 動作はエミュレータ MainCpu.cpp の Fm11FDCExec / Fm11FDCData / FdcStart に合わせる。物理層は作らない。
//  対応: Type I（RESTORE/SEEK/STEP/STEP-IN/STEP-OUT、ベリファイ）、Type II（READ/WRITE SECTOR、複数セクタ m=1）、
//        Type III READ ADDRESS（6 バイト: C,H,R,N,0,0）、Type IV FORCE INTERRUPT。READ TRACK = Record Not Found、WRITE TRACK = Write Error（未対応）。
//  データは 1 バイトずつ DRQ で渡す（CPU が $FD33 を読み書き、または DMAC が dma_rd/dma_wr）。T/H の違いは DMAC 側の責務。
//  時間: FAST=0 でエミュレータの FddWait 相当（ステップ 6/12/20/30 ms、ベリファイ 15 ms、ヘッドロード 15 ms、回転待ち 166.66 ms/回転、
//        1 バイト 16 µs（MFM）/ 32 µs（FM））。FAST=1 は待ち時間なし（試験用）。
//  イメージ: 2HD 標準（1,021,696 B）のみ。ドライブ 0/1 = ファイル 0/1。drv_ok[n] = ドライブ n にイメージあり。
`timescale 1ns/1ps
module fdc_mb8877 #(parameter CLKS_PER_US = 64, parameter LOST_US = 20000)(
    input  wire clk, input wire rst_n, input wire FAST,   // v0.5: FAST は入力（FM11.CFG の FDC_FAST）
    // CPU バス: addr = $FD30..$FD37 の下位 3 ビット
    input  wire cs, input wire we, input wire re, input wire [2:0] addr, input wire [7:0] din, output reg [7:0] dout,
    // DMAC 側のデータ・ストローブ（CPU の $FD33 アクセスと同じ働き）
    input  wire dma_rd, input wire dma_wr, input wire [7:0] dma_wdata,
    output wire [7:0] dma_dout, output wire drq, output wire irq, output wire irq_fd2c6,
    input  wire [1:0] drv_ok_fd,        // ドライブ 0/1 にイメージあり（FD0/FD1 の種別が 2HD 256 のとき 1）
    // blk_svc クライアント B
    output reg  b_req, output wire [1:0] b_file, output reg [31:0] b_off, output reg [10:0] b_len, output reg b_wr,
    input  wire b_done, input wire b_err,
    input  wire [9:0] b_buf_addr, input wire [7:0] b_buf_wdata, input wire b_buf_we, output wire [7:0] b_buf_rdata,
    output wire [23:0] dbg);

    // ---- レジスタ ----
    reg [7:0] trk, sec, dreg, status, cmd; reg side, dens; reg [7:0] r34, r35; reg [1:0] drv; reg dirn, irq_r, drq_r;
    assign dbg = {st, drq_r, irq_r, busy_blk, status, lost[7:0]};
    assign dma_dout = dreg; assign drq = drq_r; assign irq = irq_r; assign irq_fd2c6 = irq_r;
    wire drive_ok = (drv[1] == 1'b0) && drv_ok_fd[drv[0]];
    assign b_file = {1'b0, drv[0]};

    // ---- セクタ位置 ----
    wire [31:0] pos_off; wire pos_128, pos_bad_raw;
    fdc_pos u_pos(.track(trk[6:0]), .side(side), .sector(sec[5:0]), .offset(pos_off), .len_128(pos_128), .bad(pos_bad_raw));
    wire pos_bad = pos_bad_raw | trk[7] | (|sec[7:6]);
    wire [10:0] pos_len = pos_128 ? 11'd128 : 11'd256;
    wire sect_rnf = pos_bad | trk[7] | (|sec[7:6]) | (!pos_128 & !dens);   // Record Not Found（エミュレータ: size<=0 または 密度 0 で size>128）

    // ---- バッファ（256 B、同期読み出し）----
    reg [7:0] rb [0:255]; reg [7:0] rq; reg [7:0] raddr, widx; reg [7:0] cw_data; reg cw_we; reg busy_blk;
    wire [7:0] rb_ra = busy_blk ? b_buf_addr[7:0] : raddr;
    always @(posedge clk) begin
        if (cw_we) rb[widx] <= cw_data; else if (b_buf_we && busy_blk) rb[b_buf_addr[7:0]] <= b_buf_wdata;
        // 同番地への書き込みと同時に読まない（UG285 §3.3 注[1]）。busy_blk 中の b_buf 書き込みは読み出し番地 = 書き込み番地なので常に止める
        if (!((cw_we && widx == rb_ra) || (!cw_we && b_buf_we && busy_blk))) rq <= rb[rb_ra];
    end
    assign b_buf_rdata = rq;

    // ---- 時間基準 ----
    reg [7:0] us_div; wire us_tick = (us_div == CLKS_PER_US - 1);
    always @(posedge clk or negedge rst_n) if (!rst_n) us_div <= 0; else us_div <= us_tick ? 8'd0 : us_div + 8'd1;
    localparam ROT = 166660, SLOT = 6410;                       // 26 スロット × 6,410 µs
    reg [17:0] rot;                                             // 回転位置（µs）
    always @(posedge clk or negedge rst_n) if (!rst_n) rot <= 0; else if (us_tick) rot <= (rot == ROT - 1) ? 18'd0 : rot + 18'd1;
    reg [23:0] dly;                                             // 待ち時間（µs）
    wire [17:0] sm1 = {12'd0, sec[5:0] - 6'd1};
    reg [17:0] tgt_a, tgt_b, tgt_r, rwait_r; reg [31:0] off_r;       // 6410 = 4096+2048+256+8+2。段ごとに加算を分ける（Fmax）
    function [23:0] rate_us(input [1:0] r); rate_us = (r == 0) ? 24'd6000 : (r == 1) ? 24'd12000 : (r == 2) ? 24'd20000 : 24'd30000; endfunction

    // ---- FSM ----
    localparam S_IDLE=0, S_T1=1, S_T1E=2, S_WAIT=3, S_FETCH=4, S_FWAIT=5, S_RD0=6, S_RD1=7, S_RD2=8, S_RDP=9, S_WRQ=10, S_WRP=11,
               S_FLUSH=12, S_FLWAIT=13, S_NEXT=14, S_FIN=15, S_RA=16, S_RA1=17, S_W1=19, S_W2=20, S_W3=21, S_W4=22;
    reg [7:0] steps_left; reg [23:0] rate_r;
    reg [4:0] st; reg [10:0] i, n; reg [7:0] fin_st; reg [3:0] kind; reg [7:0] t1_new; reg t1_verify; reg [7:0] t1_trk; reg [5:0] rcnt;
    reg [15:0] lost;                                            // DRQ が長く放置された時間（µs）。DMA カウントが尽きた場合などに終了させる
    reg [23:0] bytep;                                           // 1 バイトの時間（µs）
    wire rd_stb = (cs & re & (addr == 3'd3)) | dma_rd;
    wire wr_stb = (cs & we & (addr == 3'd3)) | dma_wr;
    wire [7:0] wr_val = dma_wr ? dma_wdata : din;
    wire cmd_wr = cs & we & (addr == 3'd0);
    wire is_t2 = cmd[7] & ~cmd[6]; wire is_wr = cmd[5];

    task fin(input [7:0] s); begin fin_st <= s; st <= S_FIN; end endtask

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            r34 <= 0; r35 <= 0; trk <= 0; sec <= 1; dreg <= 0; status <= 0; cmd <= 0; side <= 0; dens <= 0; drv <= 0; dirn <= 0; irq_r <= 0; drq_r <= 0;
            st <= S_IDLE; b_req <= 0; b_off <= 0; b_len <= 0; b_wr <= 0; dly <= 0; i <= 0; n <= 0; fin_st <= 0; kind <= 0; t1_new <= 0;
            t1_verify <= 0; t1_trk <= 0; rcnt <= 0; bytep <= 0; lost <= 0; cw_we <= 0; widx <= 0; cw_data <= 0; raddr <= 0; busy_blk <= 0;
        end else begin
            cw_we <= 0;
            if (!drq_r) lost <= 0; else if (us_tick && lost != 16'hFFFF) lost <= lost + 16'd1;
            // ---- レジスタ書き込み ----
            if (cs & we) case (addr)
                3'd1: trk <= din; 3'd2: sec <= din; 3'd3: if (!drq_r || is_wr == 1'b0) dreg <= din;
                3'd4: begin side <= din[0]; dens <= din[6]; r34 <= din; end
                3'd5: begin drv <= din[1:0]; r35 <= din; end
                default: ;
            endcase
            // ---- v0.6: ステータス・レジスタ（$FD30）の読み出しで IRQ（INTRQ）を消す。MB8877 の仕様（INTRQ はステータスの読み出しか次のコマンドで解除）。
            //      OS-9 の Disk ドライバは $FD37 bit6 をポーリングし（F$IRQ パケット 00 40 01）、割り込み処理で [$00AA,U] = $FD30 を読んで解除する。
            //      $FD37 は INTRQ/DRQ の読み返しで、読んでも消えない（エミュレータ Fm11gtk は $FD37 の読み出しで消すが、実機の根拠はない）。
            if (cs & re & (addr == 3'd0)) irq_r <= 0;
            // ---- コマンド ----
            if (cmd_wr) begin
                cmd <= din; irq_r <= 0;
                if (din[7:4] == 4'hD) begin                                 // FORCE INTERRUPT
                    st <= S_IDLE; drq_r <= 0; b_req <= 0; busy_blk <= 0; status <= 8'h00; irq_r <= 1;
                end else if (!din[7]) begin                                 // Type I
                    status <= 8'h01; kind <= 1;
                    case (din[6:5])
                        2'b00: if (!din[4]) begin t1_new <= 8'd0; dirn <= 1'b1; t1_trk <= trk; end
                               else begin t1_new <= dreg; dirn <= (trk > dreg); t1_trk <= (trk > dreg) ? trk - dreg : dreg - trk; end
                        2'b01: begin t1_new <= dirn ? trk - 8'd1 : trk + 8'd1; t1_trk <= 8'd1; end
                        2'b10: begin dirn <= 1'b0; t1_new <= trk + 8'd1; t1_trk <= 8'd1; end
                        2'b11: begin dirn <= 1'b1; t1_new <= trk - 8'd1; t1_trk <= 8'd1; end
                    endcase
                    t1_verify <= din[2];
                    st <= S_T1;
                end else if (!din[6]) begin                                 // Type II
                    status <= 8'h01; kind <= 2;
                    st <= S_WAIT;
                end else begin                                              // Type III
                    status <= 8'h01; kind <= 3; st <= S_WAIT;
                end
            end
            case (st)
            S_IDLE: ;
            // ---- Type I: 待ち時間を数えてから結果を反映 ----
            S_T1: begin
                rate_r <= rate_us(cmd[1:0]); steps_left <= (cmd[6:5] == 2'b00) ? t1_trk : 8'd1;
                dly <= (FAST || (cmd[6:5] == 2'b00 && t1_trk == 8'd0)) ? 24'd0 : rate_us(cmd[1:0]); st <= S_T1E;
            end
            S_T1E: if (dly == 0 && steps_left > 1) begin steps_left <= steps_left - 8'd1; dly <= FAST ? 24'd0 : rate_r; end
            else if (dly == 0 && steps_left == 1 && cmd[2] && !FAST) begin steps_left <= 8'd0; dly <= 24'd15000; end
            else if (dly == 0) begin
                // ベリファイ: ドライブ無し = Not Ready、トラックが範囲外 = Seek Error
                if (cmd[6:5] == 2'b00 || cmd[6:5] == 2'b10 || cmd[6:5] == 2'b11 || cmd[4]) trk <= t1_new;
                if (cmd[2] && !drive_ok) fin(8'h80);
                else if (cmd[2] && t1_new > 8'd76) fin(8'h10);
                else fin(8'h00);
            end else if (us_tick | FAST) dly <= (dly == 0) ? 24'd0 : dly - 24'd1;
            // ---- Type II/III: ヘッドロード + 回転待ち ----
            S_WAIT: begin
                if (!drive_ok) fin(8'h80);
                else if (kind == 3) begin
                    if (cmd[7:4] == 4'hC) begin rcnt <= 0; st <= S_RA; end        // READ ADDRESS
                    else if (cmd[7:4] == 4'hE) fin(8'h10);                          // READ TRACK 未対応（エミュレータと同じ）
                    else fin(8'h20);                                                // WRITE TRACK 未対応
                end else if (sect_rnf) fin(8'h10);
                else begin
                    tgt_a <= (sm1 << 12) + (sm1 << 11); tgt_b <= (sm1 << 8) + (sm1 << 3) + (sm1 << 1); off_r <= pos_off;
                    st <= S_W1; i <= 0; n <= pos_len;
                end
            end
            S_W1: begin tgt_r <= tgt_a + tgt_b; st <= S_W2; end
            S_W2: begin rwait_r <= (tgt_r >= rot) ? tgt_r - rot : tgt_r + ROT - rot; st <= S_W3; end
            S_W3: begin dly <= FAST ? 24'd0 : (cmd[2] ? 24'd15000 : 24'd0) + {6'd0, rwait_r}; st <= S_FETCH; end
            S_RA: begin   // 6 バイト（C,H,R,N,0,0）を DRQ で渡す。ここでは dly を使わない
                if (!drq_r) begin
                    case (rcnt) 0: dreg <= trk; 1: dreg <= {7'd0, side}; 2: dreg <= 8'd1; 3: dreg <= pos_128 ? 8'd0 : 8'd1; default: dreg <= 8'd0; endcase
                    drq_r <= 1; status <= 8'h03;
                end else if (rd_stb) begin
                    drq_r <= 0; status <= 8'h01;
                    if (rcnt == 6'd5) fin(8'h00); else rcnt <= rcnt + 6'd1;
                end
            end
            S_FETCH: if (dly != 0) begin if (us_tick | FAST) dly <= dly - 24'd1; end
                else begin
                    bytep <= FAST ? 24'd0 : (pos_128 ? 24'd32 : 24'd16);
                    if (!is_wr) begin b_req <= 1; b_off <= off_r; b_len <= n; b_wr <= 0; busy_blk <= 1; st <= S_FWAIT; end
                    else begin i <= 0; st <= S_WRQ; end
                end
            S_FWAIT: if (b_done) begin b_req <= 0; busy_blk <= 0; if (b_err) fin(8'h80); else begin i <= 0; st <= S_RD0; end end
            // ---- 読み出し: 1 バイトずつ DRQ ----
            S_RD0: if (dly != 0) begin if (us_tick | FAST) dly <= dly - 24'd1; end
                   else begin raddr <= i[7:0]; st <= S_RD1; end
            S_RD1: st <= S_RD2;
            S_RD2: begin dreg <= rq; drq_r <= 1; status <= 8'h03; st <= S_RDP; end
            S_RDP: if (drq_r && lost >= LOST_US) begin drq_r <= 0; fin(8'h00); end   // エミュレータ: DMA カウントが尽きたら通常終了
            else if (rd_stb) begin
                drq_r <= 0; status <= 8'h01; dly <= bytep;
                if (i + 11'd1 == n) st <= S_NEXT; else begin i <= i + 11'd1; st <= S_RD0; end
            end
            // ---- 書き込み: DRQ でバイトを受けてバッファへ ----
            S_WRQ: begin
                if (!drq_r) begin drq_r <= 1; status <= 8'h03; end
                else if (lost >= LOST_US) begin drq_r <= 0; fin(8'h04); end    // Lost Data
                else if (wr_stb) begin
                    cw_data <= wr_val; widx <= i[7:0]; cw_we <= 1; drq_r <= 0; status <= 8'h01;
                    if (i + 11'd1 == n) st <= S_FLUSH; else i <= i + 11'd1;
                end
            end
            S_FLUSH: begin b_req <= 1; b_off <= off_r; b_len <= n; b_wr <= 1; busy_blk <= 1; st <= S_FLWAIT; end
            S_FLWAIT: if (b_done) begin b_req <= 0; busy_blk <= 0; if (b_err) fin(8'h20); else st <= S_NEXT; end
            // ---- 次のセクタ / 終了 ----
            S_NEXT: begin
                if (cmd[4]) begin
                    sec <= sec + 8'd1;
                    st <= 5'd18;                                            // 次セクタ判定（sec 更新の次クロックで pos が反映される）
                end else fin(8'h00);
            end
            5'd18: begin
                if (sect_rnf) fin(8'h00);                                   // エミュレータ: 次が無ければ通常終了
                else begin i <= 0; n <= pos_len; dly <= 0; off_r <= pos_off; st <= S_FETCH; end
            end
            S_FIN: begin status <= fin_st; irq_r <= 1; drq_r <= 0; st <= S_IDLE; end
            default: st <= S_IDLE;
            endcase
        end
    end
    // 読み出し側の簡易な待ち（S_FWAIT 以降のバイト間隔は FAST=0 のとき dly で消費）
    always @* begin
        case (addr)
            3'd0: dout = status; 3'd1: dout = trk; 3'd2: dout = sec; 3'd3: dout = dreg;
            3'd4: dout = r34; 3'd5: dout = r35; 3'd6: dout = {2'b11, 4'b0000, drv_ok_fd[1], drv_ok_fd[0]};
            3'd7: dout = {1'b0, irq_r, 6'd0};
            default: dout = 8'h00;
        endcase
    end
endmodule
