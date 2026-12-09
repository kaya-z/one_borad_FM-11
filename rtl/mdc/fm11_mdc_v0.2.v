// ライセンス: MIT（リポジトリの LICENSE）。原作者 Shin'ichi KAYANUMA の Fm11gtk/fpga/rtl/fm11_mdc.v（オリジナル作品）を改変したもの（2026-12-10 にライセンス表記を追記）。
// fm11_mdc_v0.2.v  版: 0.2  作成: 2026-12-06
// 元: emulator/Fm11gtk/fpga/rtl/fm11_mdc.v（版名なし。v0.1 とみなす）。変更点: CHR → LBA の乗加算（mulh + 加算 + シフト）が 1 クロックの組み合わせで 18 ns かかり
//     54 MHz の律速になったため、状態 X_LBA を追加して 2 クロックに分割した（機能は不変。コマンド実行は 1 クロック長くなるだけ）。
// fm11_mdc.v : FM-11 MDC (hard disk controller) compatible storage interface core
//
// Behaviour is derived from the Linux/Windows FM-11 simulator (Fm11MDC*, GetIoByte/SetIoByte) and
// from the OS-9 "Hard" driver; see docs/FM11_HDD_INTERFACE_SPEC.md.  HD0 only.
//
// Bus side  : $FDC0-$FDC3 (CMD/STATUS, DATA, CONTROL, STATUS2) + $FD2C bit2 (HD interrupt flag)
//             + DMA data strobes (*BUSACKn) for sector transfers (burst, 256 bytes per sector).
// Backend   : 256-byte sector buffer (port B) + request/ack handshake to an SD/FAT32 layer.
//
// All FM-11 inputs are expected at 3.3V logic level, positive logic (an external stage converts
// the 5V active-low bus signals).  Naming: *_oc outputs are "pull the open-collector bus line low".
`timescale 1ns/1ps
module fm11_mdc #(
    parameter IRQ_ON_PREQ = 0,         // 1: also raise IRQ at parameter request (simulator behaviour)
    parameter EXT_DECODE  = 0          // 1: address decode is done outside (sel_mdc_in / sel_2c_in), ab[1:0] only
)(
    input  wire        clk,            // >= 50 MHz
    input  wire        rst_n,          // FM-11 *RESET (already level shifted, active low)

    // ---- FM-11 expansion bus ----
    input  wire [7:0]  ab,             // AB0..AB7
    input  wire        page_fd,        // 1 when AB15..AB8 == $FD (external gate)   [EXT_DECODE=0]
    input  wire        sel_mdc_in,     // 1 when AB15..AB2 == $FDC0>>2              [EXT_DECODE=1]
    input  wire        sel_2c_in,      // 1 when AB15..AB2 == $FD2C>>2 (AB1/AB0 are checked here) [EXT_DECODE=1]
    input  wire        eb,             // 1 while the E clock phase of a CPU/DMA cycle is active
    input  wire        rwb,            // RWB as seen on the bus
    input  wire        ioihb_n,        // *IOIHB (low = I/O inhibited, i.e. DMA owns the bus)
    input  wire        busack_n,       // *BUSACK2 (low = one DMA byte transfer in progress)
    input  wire [7:0]  db_in,          // DB0..DB7 (from transceiver)
    output wire [7:0]  db_out,         // DB0..DB7 (to transceiver)
    output wire        db_drive,       // 1: transceiver direction = card drives the bus
    output wire        db_en,          // 1: transceiver enabled (card selected / DMA cycle)
    output wire        fd2c_bit2_low,  // open-drain pull of DB2 low while reading $FD2C
    output wire        irq_oc,         // pull *IRQ2 low
    output wire        busreq_oc,      // pull *BUSREQ2 low

    // ---- storage backend (SD) ----
    output reg         sd_req,         // request, held until sd_done
    output reg         sd_wr,          // 0: read sector into buffer, 1: write buffer to sector
    output reg  [31:0] sd_lba,         // 256-byte sector number
    input  wire        sd_done,
    input  wire        sd_err,
    input  wire [7:0]  bb_addr,        // sector buffer, port B
    input  wire [7:0]  bb_din,
    input  wire        bb_we,
    output wire [7:0]  bb_dout,
    input  wire        media_ok,       // card present and image opened
    input  wire        wp,             // write protected
    input  wire [31:0] img_sectors     // size of HD0.IMG in 256-byte sectors
);

    // --------------------------------------------------------------- drive type table
    // {code, cylinders, heads}
    function [27:0] tinfo;
        input [3:0] idx;
        begin
            case (idx)
                4'd0: tinfo = {8'h04, 16'd157, 4'd4};
                4'd1: tinfo = {8'h08, 16'd315, 4'd2};
                4'd2: tinfo = {8'h05, 16'd157, 4'd6};
                4'd3: tinfo = {8'h09, 16'd315, 4'd4};
                4'd4: tinfo = {8'h0A, 16'd315, 4'd6};
                4'd5: tinfo = {8'h0C, 16'd315, 4'd8};
                4'd6: tinfo = {8'h14, 16'd747, 4'd4};
                4'd7: tinfo = {8'h15, 16'd747, 4'd7};
                4'd8: tinfo = {8'h16, 16'd747, 4'd11};
                default: tinfo = {8'h0C, 16'd315, 4'd8};
            endcase
        end
    endfunction

    function [31:0] mulh;               // cylinders x heads without a hardware multiplier (heads < 16)
        input [15:0] cyl;
        input [3:0]  h;
        begin
            mulh = (h[0] ? {16'd0, cyl}       : 32'd0) + (h[1] ? {15'd0, cyl, 1'b0}  : 32'd0) +
                   (h[2] ? {14'd0, cyl, 2'b00} : 32'd0) + (h[3] ? {13'd0, cyl, 3'b000} : 32'd0);
        end
    endfunction
    function [3:0] tfind;               // drive type code -> table index (4'hF = unknown)
        input [7:0] code;
        integer k;
        begin
            tfind = 4'hF;
            for (k = 8; k >= 0; k = k - 1)
                if (tinfo(k[3:0]) >> 20 == {20'd0, code}) tfind = k[3:0];
        end
    endfunction
    function [31:0] tcap;               // capacity of a drive type in 256-byte sectors
        input [3:0] idx;
        reg [27:0] t;
        begin
            t = tinfo(idx);
            tcap = mulh(t[19:4], t[3:0]) << 5;
        end
    endfunction

    // --------------------------------------------------------------- state
    localparam S_IDLE = 2'd0, S_PARAM = 2'd1, S_EXEC = 2'd2, S_RESULT = 2'd3;
    localparam X_DECODE = 4'd0, X_RW_CHK = 4'd1, X_SD_REQ = 4'd2, X_SD_WAIT = 4'd3, X_SD_END = 4'd4,
               X_DMA = 4'd5, X_ADV = 4'd6, X_RW_DONE = 4'd7, X_FIN = 4'd8, X_DMA_START = 4'd9, X_LBA = 4'd10, X_F1 = 4'd11, X_F2 = 4'd12;

    reg [1:0]  state;
    reg [3:0]  xs;
    reg [7:0]  cmd;
    reg [7:0]  pam [0:7];
    reg [3:0]  pam_cnt, pam_max;
    reg [7:0]  res [0:9];
    reg [3:0]  res_idx;
    reg [7:0]  c0, c2, c3;
    reg        irq_pend;
    reg [3:0]  type_idx;
    reg        bin_mode;

    wire [27:0] ti        = tinfo(type_idx);
    wire [7:0]  ti_code   = ti[27:20];
    wire [15:0] ti_cyl    = ti[19:4];
    wire [3:0]  ti_heads  = ti[3:0];
    wire [31:0] ti_total  = mulh(ti_cyl, ti_heads) << 5;

    wire [2:0] unit_hi = {1'b0, c2[1:0]};
    wire       unit_zero = (c2[1:0] == 2'b00) && (pam[0][0] == 1'b0);

    // --------------------------------------------------------------- input synchronisers
    wire dec_c  = (EXT_DECODE != 0) ? sel_mdc_in : (page_fd & (ab[7:2] == 6'b110000));
    wire dec_2c = (EXT_DECODE != 0) ? (sel_2c_in & (ab[1:0] == 2'b00)) : (page_fd & (ab == 8'h2C));   // external part: AB15..AB2 == $FD2C>>2
    wire sel_c_raw  = dec_c  & ioihb_n & eb;
    wire sel_2c_raw = dec_2c & ioihb_n & eb;

    reg [1:0] s_selc, s_ack;
    reg [1:0] s_rwb;
    reg [7:0] s_db0, s_db1;
    reg [1:0] s_ab0, s_ab1;
    reg       selc_d, ack_d;
    reg [1:0] cap_ab;
    reg       cap_rwb;
    reg [7:0] cap_db;
    reg [7:0] cap_dma;

    wire selc_s = s_selc[1];
    wire ack_s  = s_ack[1];

    always @(posedge clk) begin
        s_selc <= {s_selc[0], sel_c_raw};
        s_ack  <= {s_ack[0], ~busack_n};
        s_rwb  <= {s_rwb[0], rwb};
        s_db0  <= db_in;  s_db1 <= s_db0;
        s_ab0  <= ab[1:0]; s_ab1 <= s_ab0;
        selc_d <= selc_s;
        ack_d  <= ack_s;
        if (selc_s) begin cap_ab <= s_ab1; cap_rwb <= s_rwb[1]; cap_db <= s_db1; end
        if (ack_s)  cap_dma <= s_db1;
    end
    wire cyc_end = selc_d & ~selc_s;      // end of a $FDC0-3 access
    wire ack_end = ack_d  & ~ack_s;       // end of one DMA byte strobe

    // --------------------------------------------------------------- sector buffer (one single-port RAM -> one BSRAM)
    // The backend owns the RAM while a sector request is pending (sd_req), the DMA engine owns it otherwise.
    reg [7:0] sbuf [0:255];
    reg [7:0] m_q;
    reg [8:0] dma_idx;
    reg       dma_we;
    reg [7:0] dma_widx;
    wire       own_be = sd_req;
    wire [7:0] m_addr = own_be ? bb_addr : (dma_we ? dma_widx : dma_idx[7:0]);
    wire       m_we   = own_be ? bb_we   : dma_we;
    wire [7:0] m_din  = own_be ? bb_din  : cap_dma;
    always @(posedge clk) begin
        if (m_we) sbuf[m_addr] <= m_din;
        m_q <= sbuf[m_addr];
    end
    wire [7:0] abuf_q = m_q;
    assign bb_dout = m_q;

    // --------------------------------------------------------------- bus outputs
    reg        busreq_r, dma_out;           // dma_out: card -> memory (device read)
    wire       dma_drive = busreq_r & dma_out & ~busack_n;
    wire [7:0] res_byte  = (state == S_RESULT) ? res[res_idx] : 8'h00;
    reg  [7:0] rdata;
    always @(*) begin
        case (ab[1:0])
            2'd0: rdata = c0;
            2'd1: rdata = res_byte;
            2'd2: rdata = c2;
            default: rdata = c3;
        endcase
    end
    assign db_out        = dma_drive ? abuf_q : rdata;
    assign db_drive      = (sel_c_raw & rwb) | dma_drive;
    assign db_en         = sel_c_raw | (busreq_r & ~busack_n);
    assign fd2c_bit2_low = sel_2c_raw & rwb & irq_pend & c2[7];
    assign irq_oc        = irq_pend & c2[7];
    assign busreq_oc     = busreq_r;

    // --------------------------------------------------------------- helpers
    task setres;
        input [7:0] a, b, c, d;
        input       echo;
        begin
            res[0] <= a; res[1] <= b; res[2] <= c; res[3] <= d;
            res[4] <= echo ? pam[2] : 8'h00;
            res[5] <= echo ? pam[3] : 8'h00;
            res[6] <= echo ? pam[4] : 8'h00;
            res[7] <= echo ? pam[5] : 8'h00;
            res[8] <= echo ? pam[6] : 8'h00;
            res[9] <= echo ? pam[7] : 8'h00;
        end
    endtask

    // working registers for transfers
    reg [31:0] lba, lba_end_chk;
    reg [15:0] cyl_c;
    reg [4:0]  rec_c;
    reg [3:0]  head_c;
    reg [15:0] bytes_left;
    reg [8:0]  dma_len;
    reg        wr_cmd, all_rec;
    reg [7:0]  r_err0, r_err1, r_err2, r_err3;
    reg        io_err;
    reg [31:0] need;
    reg [31:0] tot_r;
    reg [3:0]  tsel;
    reg        tfound;
    reg [15:0] cyl_in;
    reg [15:0] sz;
    reg [31:0] lba_calc;
    reg [31:0] mh_r;                   // mulh(cyl, heads)（X_LBA で使う）

    integer i;

    task finish_result;           // go to result phase
        begin
            c0 <= 8'h43;
            c3 <= 8'h5D;
            irq_pend <= 1'b1;
            res_idx <= 4'd0;
            state <= S_RESULT;
            xs <= X_DECODE;
        end
    endtask

    // --------------------------------------------------------------- main state machine
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state <= S_IDLE; xs <= X_DECODE;
            c0 <= 8'h80; c2 <= 8'h00; c3 <= 8'h10;
            irq_pend <= 1'b0; type_idx <= 4'd5; bin_mode <= 1'b0;
            busreq_r <= 1'b0; dma_out <= 1'b0; dma_we <= 1'b0; dma_idx <= 9'd0;
            sd_req <= 1'b0; sd_wr <= 1'b0; sd_lba <= 32'd0;
            pam_cnt <= 0; pam_max <= 0; res_idx <= 0; cmd <= 0;
            for (i = 0; i < 8; i = i + 1) pam[i] <= 8'h00;
            for (i = 0; i < 10; i = i + 1) res[i] <= 8'h00;
        end else begin
            dma_we <= 1'b0;

            // ------------------------------------------------ CPU register accesses
            if (cyc_end) begin
                if (!cap_rwb) begin
                    case (cap_ab)
                    2'd0: if (state != S_EXEC) begin          // $FDC0 write: command
                            cmd <= cap_db;
                            c0 <= 8'h00; c3 <= 8'h11; irq_pend <= 1'b0;
                            for (i = 0; i < 10; i = i + 1) res[i] <= 8'h00;
                            res_idx <= 0; pam_cnt <= 0;
                            case (cap_db)
                                8'h10, 8'h11, 8'h12, 8'h13, 8'h14: begin pam_max <= 4'd2; state <= S_PARAM; c0 <= 8'h21; c3 <= 8'h35; if (IRQ_ON_PREQ) irq_pend <= 1'b1; end
                                8'h20, 8'h22, 8'h23, 8'h24, 8'h26, 8'h28, 8'h29, 8'h2A, 8'h2B, 8'h70, 8'h71, 8'h72:
                                       begin pam_max <= 4'd8; state <= S_PARAM; c0 <= 8'h21; c3 <= 8'h35; if (IRQ_ON_PREQ) irq_pend <= 1'b1; end
                                8'h01: begin   // NOP : immediate result (stale parameters echoed)
                                    pam_max <= 4'd0;
                                    res[0] <= 8'h10; res[4] <= pam[2]; res[5] <= pam[3]; res[6] <= pam[4];
                                    res[7] <= pam[5]; res[8] <= pam[6]; res[9] <= pam[7];
                                    finish_result;
                                end
                                default: begin // unknown command : reject immediately
                                    pam_max <= 4'd0;
                                    res[0] <= 8'h80; res[1] <= 8'h80; res[2] <= 8'h01; res[8] <= cap_db;
                                    finish_result;
                                end
                            endcase
                          end
                    2'd1: if (state == S_PARAM) begin           // $FDC1 write: parameter
                            pam[pam_cnt[2:0]] <= cap_db;
                            pam_cnt <= pam_cnt + 4'd1;
                            if (pam_cnt + 4'd1 == pam_max) begin
                                c0 <= c0 & ~8'h21;
                                c3 <= c3 & ~8'h26;
                                irq_pend <= 1'b0;
                                state <= S_EXEC; xs <= X_DECODE;
                            end
                          end
                    2'd2: begin                                   // $FDC2 write: control
                            c2 <= cap_db;
                            if (cap_db[3]) begin                  // soft reset of the state machine
                                state <= S_IDLE; xs <= X_DECODE;
                                c0 <= 8'h80; c3 <= 8'h10; irq_pend <= 1'b0;
                                busreq_r <= 1'b0; sd_req <= 1'b0;
                            end
                          end
                    default: ;
                    endcase
                end else if (cap_ab == 2'd1 && state == S_RESULT) begin   // $FDC1 read: pop result byte
                    if (res_idx == 4'd9) begin
                        state <= S_IDLE; c0 <= 8'h80; c3 <= 8'h10; irq_pend <= 1'b0;
                    end
                    res_idx <= res_idx + 4'd1;
                end
            end

            // ------------------------------------------------ command execution
            if (state == S_EXEC) begin
                case (xs)
                X_DECODE: begin
                    case (cmd)
                    8'h10: begin
                        if (!unit_zero || !media_ok) setres(8'h80, 8'h80, 8'h02, 8'h00, 1'b0);
                        else setres(8'h10, 8'h00, 8'h00, 8'h60, 1'b1);
                        xs <= X_FIN;
                    end
                    8'h11: begin
                        if (!unit_zero || !media_ok) setres(8'h80, 8'h80, 8'h02, 8'h00, 1'b0);
                        else begin
                            if (pam[0][7:4] == 4'h6) bin_mode <= 1'b0;
                            else if (pam[0][7:4] == 4'h7) bin_mode <= 1'b1;
                            setres(8'h10, 8'h00, 8'h00, 8'h60, 1'b1);
                        end
                        xs <= X_FIN;
                    end
                    8'h12, 8'h13: begin setres(8'h10, 8'h00, 8'h00, 8'h00, 1'b1); xs <= X_FIN; end
                    8'h14: begin
                        if (!unit_zero || !media_ok || pam[0][4]) begin
                            setres(8'h90, 8'h40, 8'h01, 8'h00, 1'b0); res[8] <= cmd;
                        end else begin
                            setres(8'h10, 8'h00, 8'h00, 8'h00, 1'b0);
                            res[4] <= ti_code; res[5] <= 8'h00; res[6] <= 8'h02;
                            res[7] <= 8'h04 | (bin_mode ? 8'h80 : 8'h00); res[8] <= 8'h01; res[9] <= 8'h00;
                        end
                        xs <= X_FIN;
                    end
                    8'h20, 8'h22, 8'h23, 8'h24: begin
                        // disk address -> sector number
                        cyl_in  = {pam[2], pam[3]};
                        mh_r <= mulh(cyl_in, ti_heads);
                        cyl_c <= cyl_in; head_c <= pam[4][3:0]; rec_c <= pam[5][4:0];
                        wr_cmd <= (cmd == 8'h23);
                        sz = {pam[6], pam[7]};
                        all_rec <= (sz == 16'd0);
                        bytes_left <= (sz == 16'd0) ? 16'd8192 : sz;
                        tot_r <= ti_total;
                        xs <= X_LBA;
                    end
                    8'h71: begin
                        // physical format: adopt the requested drive type
                        tsel <= tfind(pam[2]);          // v0.2: 3 クロックに分割（X_F1: 容量、X_F2: 判定）
                        xs <= X_F1;
                    end
                    default: begin   // 26 28 29 2A 2B 70 72 : not supported
                        setres(8'h80, 8'h80, 8'h01, 8'h00, 1'b0); res[8] <= cmd;
                        xs <= X_FIN;
                    end
                    endcase
                end

                X_F1: begin
                    tfound <= (tsel != 4'hF);
                    need <= (tsel != 4'hF) ? tcap(tsel) : 32'd0;
                    xs <= X_F2;
                end
                X_F2: begin
                    if (!unit_zero || !media_ok) setres(8'h80, 8'h80, 8'h02, 8'h00, 1'b0);
                    else if (pam[5] == 8'h02 && pam[6] == 8'h01 && pam[7] == 8'h00 && tfound) begin
                        if (need <= img_sectors) begin
                            type_idx <= tsel; bin_mode <= 1'b0;
                            setres(8'h10, 8'h00, 8'h00, 8'h60, 1'b0);
                        end else setres(8'h80, 8'h80, 8'h10, 8'h00, 1'b0);   // image too small
                    end else setres(8'h80, 8'h80, 8'h10, 8'h00, 1'b0);
                    xs <= X_FIN;
                end

                X_LBA: begin
                    lba <= bin_mode ? {pam[2], pam[3], pam[4], pam[5]} : (((mh_r + {28'd0, pam[4][3:0]}) << 5) + {27'd0, pam[5][4:0]});
                    xs <= X_RW_CHK;
                end

                X_RW_CHK: begin
                        if (!unit_zero || !media_ok) begin
                            if (cmd == 8'h20) setres(8'h90, 8'h40, 8'h10, 8'h00, 1'b1);
                            else setres(8'h80, 8'h80, 8'h02, 8'h00, 1'b1);
                            xs <= X_FIN;
                        end else if ( lba >= tot_r || lba >= img_sectors ||
                                      (!bin_mode && (pam[5] >= 8'd32 || pam[4] >= {4'd0, ti_heads})) ) begin
                            if (cmd == 8'h20) setres(8'h90, 8'h40, 8'h10, 8'h60, 1'b1);
                            else setres(8'h80, 8'h02, 8'h80, 8'h60, 1'b1);
                            xs <= X_FIN;
                        end else if (cmd == 8'h20) begin
                            setres(8'h10, 8'h00, 8'h00, 8'h60, 1'b1);
                            xs <= X_FIN;
                        end else if (cmd == 8'h23 && wp) begin
                            setres(8'h80, 8'h80, 8'h05, 8'h60, 1'b1);       // write protected
                            xs <= X_FIN;
                        end else begin
                            io_err <= 1'b0;
                            xs <= (cmd == 8'h23) ? X_DMA_START : X_SD_REQ;
                        end
                end

                X_SD_REQ: begin
                    sd_req <= 1'b1; sd_wr <= wr_cmd; sd_lba <= lba;
                    xs <= X_SD_WAIT;
                end
                X_SD_WAIT: if (sd_done) begin
                    sd_req <= 1'b0; io_err <= sd_err;
                    xs <= X_SD_END;
                end
                X_SD_END: if (!sd_done) begin
                    if (io_err) begin
                        setres(8'h90, 8'h40, 8'h01, 8'h60, 1'b1);
                        xs <= X_FIN;
                    end else if (wr_cmd) xs <= X_ADV;
                    else xs <= X_DMA_START;
                end

                X_DMA_START: begin           // set up one sector burst
                    dma_len <= (bytes_left >= 16'd256) ? 9'd256 : bytes_left[8:0];
                    dma_idx <= 9'd0;
                    dma_out <= ~wr_cmd;      // read command: card drives the bus
                    busreq_r <= 1'b1;
                    xs <= X_DMA;
                end
                X_DMA: if (ack_end) begin
                    if (wr_cmd) begin dma_we <= 1'b1; dma_widx <= dma_idx[7:0]; end   // cap_dma holds the byte that was on the bus
                    dma_idx <= dma_idx + 9'd1;
                    if (dma_idx + 9'd1 == dma_len) begin
                        busreq_r <= 1'b0;
                        xs <= wr_cmd ? X_SD_REQ : X_ADV;
                    end
                end

                X_ADV: begin                 // next sector address
                    bytes_left <= (bytes_left >= 16'd256) ? bytes_left - 16'd256 : 16'd0;
                    lba <= lba + 32'd1;
                    if (rec_c == 5'd31) begin
                        rec_c <= 5'd0;
                        if (head_c + 4'd1 == ti_heads) begin head_c <= 4'd0; cyl_c <= cyl_c + 16'd1; end
                        else head_c <= head_c + 4'd1;
                    end else rec_c <= rec_c + 5'd1;
                    if (bytes_left <= 16'd256) xs <= X_RW_DONE;
                    else xs <= wr_cmd ? X_DMA_START : X_SD_REQ;
                end
                X_RW_DONE: begin
                    res[0] <= 8'h10; res[1] <= 8'h00; res[2] <= 8'h00; res[3] <= 8'h60;
                    if (bin_mode) begin
                        pam[2] <= lba[31:24]; pam[3] <= lba[23:16]; pam[4] <= lba[15:8]; pam[5] <= lba[7:0];
                        res[4] <= lba[31:24]; res[5] <= lba[23:16]; res[6] <= lba[15:8]; res[7] <= lba[7:0];
                    end else begin
                        pam[2] <= cyl_c[15:8]; pam[3] <= cyl_c[7:0]; pam[4] <= {4'd0, head_c}; pam[5] <= {3'd0, rec_c};
                        res[4] <= cyl_c[15:8]; res[5] <= cyl_c[7:0]; res[6] <= {4'd0, head_c}; res[7] <= {3'd0, rec_c};
                    end
                    pam[6] <= all_rec ? 8'hE0 : 8'h00; pam[7] <= 8'h00;
                    res[8] <= all_rec ? 8'hE0 : 8'h00;  res[9] <= 8'h00;
                    xs <= X_FIN;
                end

                X_FIN: begin
                    res[0] <= res[0] | {4'd0, pam[0][3:0]};      // AD code
                    finish_result;
                end
                default: xs <= X_DECODE;
                endcase
            end
        end
    end
endmodule
