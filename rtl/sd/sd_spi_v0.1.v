// sd_spi_v0.1.v  版: 0.1（Fm11gtk/fpga/rtl/sd_spi.v を取り込んだもの。内容は無変更、ヘッダのみ追加）  取り込み: 2026-12-10
// 原作者: Shin'ichi KAYANUMA（Fm11gtk、オリジナル作品）  ライセンス: MIT（リポジトリの LICENSE）
// sd_spi.v : SD / SDHC card in SPI mode (mode 0) -- initialisation, 512-byte block read / write.
//
//   * power-up (>74 clocks, CMD0, CMD8, ACMD41, CMD58, CMD16) at ~400 kHz, then switches to the fast clock
//   * block read  (CMD17): bytes are streamed out on rd_valid/rd_idx/rd_data
//   * block write (CMD24): bytes are fetched on wr_idx -> wr_data (registered RAM, 2 clocks latency)
//
// clk = 100 MHz assumed:  sck = clk / (2*DIV).  DIV_INIT=125 -> 400 kHz,  DIV_FAST=4 -> 12.5 MHz.
`timescale 1ns/1ps
module sd_spi #(
    parameter DIV_INIT = 125,
    parameter DIV_FAST = 4,
    parameter ACMD41_TRIES = 6000
)(
    input  wire        clk,
    input  wire        rst_n,

    output reg         sck,
    output reg         mosi,
    input  wire        miso,
    output reg         cs_n,

    // status
    output reg         ready,        // card initialised
    output reg         init_err,
    output reg         sdhc,

    // block operation
    input  wire        op_start,     // pulse (ignored while busy)
    input  wire        op_wr,
    input  wire [31:0] op_blk,       // 512-byte block number
    output reg         op_busy,
    output reg         op_done,      // pulse
    output reg         op_err,       // valid with op_done

    // read stream
    output reg         rd_valid,
    output reg  [8:0]  rd_idx,
    output reg  [7:0]  rd_data,
    // write stream
    output reg  [8:0]  wr_idx,
    input  wire [7:0]  wr_data
);
    // ------------------------------------------------------------ SPI byte engine
    reg [7:0]  div_cur;
    reg        by_start, by_busy, by_done;
    reg [7:0]  by_tx, tx_sr, by_rx;
    reg [2:0]  bitcnt;
    reg [7:0]  cdiv;
    reg [1:0]  s_miso;
    always @(posedge clk) s_miso <= {s_miso[0], miso};

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            sck <= 1'b0; mosi <= 1'b1; by_busy <= 1'b0; by_done <= 1'b0; by_rx <= 8'hFF;
            bitcnt <= 3'd0; cdiv <= 8'd0; tx_sr <= 8'hFF;
        end else begin
            by_done <= 1'b0;
            if (by_busy) begin
                if (cdiv == 8'd0) begin
                    cdiv <= div_cur - 8'd1;
                    if (!sck) begin
                        sck <= 1'b1;
                    end else begin
                        sck <= 1'b0;
                        // Sample at the END of the bit (the falling edge), not at the rising edge: s_miso[1] is two clocks old, and with
                        // a half period of only 2 clocks (27 MHz, DIV_FAST=2) the value at the rising edge was still the previous bit
                        // (found by the FM-11 co-simulation, fpga/cosim).  The card changes MISO after the falling edge and holds it
                        // until the next one, so a sample taken just before the falling edge is always the current bit.
                        by_rx <= {by_rx[6:0], s_miso[1]};
                        if (bitcnt == 3'd7) begin
                            by_busy <= 1'b0; by_done <= 1'b1; mosi <= 1'b1;
                        end else begin
                            bitcnt <= bitcnt + 3'd1;
                            mosi <= tx_sr[6 - bitcnt];
                        end
                    end
                end else cdiv <= cdiv - 8'd1;
            end else if (by_start) begin
                by_busy <= 1'b1; bitcnt <= 3'd0; tx_sr <= by_tx; mosi <= by_tx[7];
                cdiv <= div_cur - 8'd1; sck <= 1'b0;
            end
        end
    end

    // ------------------------------------------------------------ command layer
    localparam
        S_RESET   = 6'd0,  S_PWR   = 6'd1,  S_PWR_W = 6'd2,
        S_XFER    = 6'd3,  S_XFER_W = 6'd4,
        C_B0 = 6'd5, C_B1 = 6'd6, C_B2 = 6'd7, C_B3 = 6'd8, C_B4 = 6'd9, C_B5 = 6'd10,
        C_R1 = 6'd11, C_R1C = 6'd12, C_EXT = 6'd13, C_EXTC = 6'd14, C_END = 6'd15, C_END2 = 6'd16,
        I_CMD0 = 6'd17, I_CMD0R = 6'd18, I_CMD8 = 6'd19, I_CMD8R = 6'd20, I_CMD55 = 6'd21, I_CMD55R = 6'd22,
        I_CMD41 = 6'd23, I_CMD41R = 6'd24, I_CMD58 = 6'd25, I_CMD58R = 6'd26, I_CMD16 = 6'd27, I_CMD16R = 6'd28,
        I_DONE = 6'd29, I_FAIL = 6'd30,
        IDLE = 6'd31,
        R_CMD = 6'd32, R_CMDR = 6'd33, R_TOK = 6'd34, R_TOKC = 6'd35, R_DATA = 6'd36, R_DATAC = 6'd37,
        R_CRC = 6'd38, R_CRCC = 6'd39, R_END = 6'd40, R_FAIL = 6'd41,
        W_CMD = 6'd42, W_CMDR = 6'd43, W_GAP = 6'd44, W_TOK = 6'd45, W_DATA = 6'd46, W_DATA2 = 6'd47,
        W_DATAC = 6'd48, W_CRC = 6'd49, W_CRCC = 6'd50, W_RESP = 6'd51, W_RESPC = 6'd52, W_BUSY = 6'd53,
        W_BUSYC = 6'd54, W_END = 6'd55;

    reg [5:0]  st, ret, endret;
    reg [7:0]  xtx, xrx;
    reg [5:0]  cmd_idx;
    reg [31:0] cmd_arg;
    reg [7:0]  cmd_crc;
    reg        cmd_ext;
    reg [5:0]  cmd_ret;
    reg [7:0]  r1;
    reg [31:0] r_ext;
    reg [2:0]  ext_cnt;
    reg [4:0]  poll;
    reg [15:0] tries;
    reg [23:0] tmo;
    reg [31:0] blk_r;
    reg        v2;
    reg [9:0]  nbytes;
    reg [3:0]  pwr_cnt;
    reg [3:0]  wcnt;

    task call_cmd;
        input [5:0] idx; input [31:0] arg; input [7:0] crc; input ext; input [5:0] rts;
        begin cmd_idx <= idx; cmd_arg <= arg; cmd_crc <= crc; cmd_ext <= ext; cmd_ret <= rts; st <= C_B0; end
    endtask
    task xfer;               // transfer one byte and continue in state r
        input [7:0] t; input [5:0] r;
        begin xtx <= t; ret <= r; st <= S_XFER; end
    endtask

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            st <= S_RESET; cs_n <= 1'b1; ready <= 1'b0; init_err <= 1'b0; sdhc <= 1'b0;
            op_busy <= 1'b0; op_done <= 1'b0; op_err <= 1'b0; rd_valid <= 1'b0; rd_idx <= 9'd0; rd_data <= 8'h00;
            wr_idx <= 9'd0; div_cur <= DIV_INIT[7:0]; by_start <= 1'b0; pwr_cnt <= 4'd0; v2 <= 1'b0;
            xtx <= 8'hFF; ret <= 6'd0; endret <= 6'd0; r1 <= 8'hFF; tries <= 16'd0;
            cmd_idx <= 0; cmd_arg <= 0; cmd_crc <= 0; cmd_ext <= 0; cmd_ret <= 0; r_ext <= 0; ext_cnt <= 0;
            poll <= 0; tmo <= 0; blk_r <= 0; nbytes <= 0; xrx <= 8'hFF; wcnt <= 0;
        end else begin
            by_start <= 1'b0; op_done <= 1'b0; rd_valid <= 1'b0;
            case (st)
            // ---------------------------------------------------- byte transfer primitive
            S_XFER:   begin by_tx <= xtx; by_start <= 1'b1; st <= S_XFER_W; end
            S_XFER_W: if (by_done) begin xrx <= by_rx; st <= ret; end

            // ---------------------------------------------------- command primitive (SPI mode frame)
            C_B0: begin cs_n <= 1'b0; xfer({2'b01, cmd_idx}, C_B1); end
            C_B1: xfer(cmd_arg[31:24], C_B2);
            C_B2: xfer(cmd_arg[23:16], C_B3);
            C_B3: xfer(cmd_arg[15:8],  C_B4);
            C_B4: xfer(cmd_arg[7:0],   C_B5);
            C_B5: begin poll <= 5'd0; xfer(cmd_crc, C_R1); end
            C_R1: xfer(8'hFF, C_R1C);
            C_R1C: begin
                if (!xrx[7]) begin
                    r1 <= xrx; ext_cnt <= 3'd0; r_ext <= 32'd0;
                    st <= cmd_ext ? C_EXT : cmd_ret;
                end else if (poll == 5'd15) begin r1 <= 8'hFF; st <= cmd_ret; end
                else begin poll <= poll + 5'd1; st <= C_R1; end
            end
            C_EXT:  xfer(8'hFF, C_EXTC);
            C_EXTC: begin
                r_ext <= {r_ext[23:0], xrx};
                ext_cnt <= ext_cnt + 3'd1;
                st <= (ext_cnt == 3'd3) ? cmd_ret : C_EXT;
            end
            C_END:  begin cs_n <= 1'b1; xfer(8'hFF, C_END2); end     // release the card, 8 extra clocks
            C_END2: st <= endret;

            // ---------------------------------------------------- initialisation
            S_RESET: begin cs_n <= 1'b1; pwr_cnt <= 4'd0; div_cur <= DIV_INIT[7:0]; st <= S_PWR; end
            S_PWR:   begin xfer(8'hFF, S_PWR_W); end                  // 12 x 8 clocks with CS high
            S_PWR_W: begin pwr_cnt <= pwr_cnt + 4'd1; st <= (pwr_cnt == 4'd11) ? I_CMD0 : S_PWR; end
            I_CMD0:  call_cmd(6'd0, 32'd0, 8'h95, 1'b0, I_CMD0R);
            I_CMD0R: begin
                if (r1 == 8'h01) begin tries <= 16'd0; st <= I_CMD8; end
                else if (tries == 16'd20) st <= I_FAIL;
                else begin tries <= tries + 16'd1; endret <= I_CMD0; st <= C_END; end
            end
            I_CMD8:  call_cmd(6'd8, 32'h0000_01AA, 8'h87, 1'b1, I_CMD8R);
            I_CMD8R: begin
                if (r1[2]) begin v2 <= 1'b0; endret <= I_CMD55; tries <= 16'd0; st <= C_END; end        // illegal command: SD v1
                else if (r1 == 8'h01 && r_ext[11:0] == 12'h1AA) begin v2 <= 1'b1; endret <= I_CMD55; tries <= 16'd0; st <= C_END; end
                else st <= I_FAIL;
            end
            I_CMD55: call_cmd(6'd55, 32'd0, 8'h65, 1'b0, I_CMD55R);
            I_CMD55R: begin endret <= I_CMD41; st <= C_END; end
            I_CMD41: call_cmd(6'd41, v2 ? 32'h4000_0000 : 32'd0, 8'h77, 1'b0, I_CMD41R);
            I_CMD41R: begin
                if (r1 == 8'h00) begin endret <= I_CMD58; st <= C_END; end
                else if (tries == ACMD41_TRIES[15:0]) st <= I_FAIL;
                else begin tries <= tries + 16'd1; endret <= I_CMD55; st <= C_END; end
            end
            I_CMD58: call_cmd(6'd58, 32'd0, 8'hFD, 1'b1, I_CMD58R);
            I_CMD58R: begin sdhc <= (r1 == 8'h00) && r_ext[30]; endret <= (r_ext[30] && r1 == 8'h00) ? I_DONE : I_CMD16; st <= C_END; end
            I_CMD16: call_cmd(6'd16, 32'd512, 8'h15, 1'b0, I_CMD16R);
            I_CMD16R: begin endret <= (r1 == 8'h00) ? I_DONE : I_FAIL; st <= C_END; end
            I_DONE:  begin div_cur <= DIV_FAST[7:0]; ready <= 1'b1; init_err <= 1'b0; st <= IDLE; end
            I_FAIL:  begin cs_n <= 1'b1; init_err <= 1'b1; ready <= 1'b0; st <= IDLE; end

            // ---------------------------------------------------- idle: accept block operations
            IDLE: if (op_start && ready && !op_busy) begin
                    op_busy <= 1'b1; blk_r <= op_blk;
                    st <= op_wr ? W_CMD : R_CMD;
                  end

            // ---------------------------------------------------- block read
            R_CMD:  call_cmd(6'd17, sdhc ? blk_r : {blk_r[22:0], 9'd0}, 8'hFF, 1'b0, R_CMDR);
            R_CMDR: begin
                if (r1 != 8'h00) begin op_err <= 1'b1; st <= R_FAIL; end
                else begin tmo <= 24'd0; st <= R_TOK; end
            end
            R_TOK:  xfer(8'hFF, R_TOKC);
            R_TOKC: begin
                if (xrx == 8'hFE) begin nbytes <= 10'd0; st <= R_DATA; end
                else if (tmo == 24'h03FFFF) begin op_err <= 1'b1; st <= R_FAIL; end
                else begin tmo <= tmo + 24'd1; st <= R_TOK; end
            end
            R_DATA:  xfer(8'hFF, R_DATAC);
            R_DATAC: begin
                rd_valid <= 1'b1; rd_idx <= nbytes[8:0]; rd_data <= xrx;
                nbytes <= nbytes + 10'd1;
                st <= (nbytes == 10'd511) ? R_CRC : R_DATA;
                if (nbytes == 10'd511) nbytes <= 10'd0;
            end
            R_CRC:  xfer(8'hFF, R_CRCC);
            R_CRCC: begin nbytes <= nbytes + 10'd1; st <= (nbytes == 10'd1) ? R_END : R_CRC; end
            R_END:  begin op_err <= 1'b0; endret <= 6'd63; st <= C_END; end
            R_FAIL: begin endret <= 6'd63; st <= C_END; end

            // ---------------------------------------------------- block write
            W_CMD:  call_cmd(6'd24, sdhc ? blk_r : {blk_r[22:0], 9'd0}, 8'hFF, 1'b0, W_CMDR);
            W_CMDR: begin
                if (r1 != 8'h00) begin op_err <= 1'b1; endret <= 6'd63; st <= C_END; end
                else st <= W_GAP;
            end
            W_GAP:  xfer(8'hFF, W_TOK);
            W_TOK:  begin wr_idx <= 9'd0; nbytes <= 10'd0; xfer(8'hFE, W_DATA); end
            W_DATA: begin wr_idx <= nbytes[8:0]; wcnt <= 4'd0; st <= W_DATA2; end   // present the address
            W_DATA2: begin wcnt <= wcnt + 4'd1; if (wcnt == 4'd3) xfer(wr_data, W_DATAC); end   // RAM latency
            W_DATAC: begin
                nbytes <= nbytes + 10'd1;
                if (nbytes == 10'd511) begin nbytes <= 10'd0; st <= W_CRC; end else st <= W_DATA;
            end
            W_CRC:  xfer(8'hFF, W_CRCC);
            W_CRCC: begin nbytes <= nbytes + 10'd1; st <= (nbytes == 10'd1) ? W_RESP : W_CRC; end
            W_RESP: xfer(8'hFF, W_RESPC);
            W_RESPC: begin
                if (xrx[4:0] == 5'b00101) begin tmo <= 24'd0; st <= W_BUSY; end
                else begin op_err <= 1'b1; endret <= 6'd63; st <= C_END; end
            end
            W_BUSY:  xfer(8'hFF, W_BUSYC);
            W_BUSYC: begin
                if (xrx == 8'hFF) begin op_err <= 1'b0; endret <= 6'd63; st <= C_END; end
                else if (tmo == 24'hFFFFFF) begin op_err <= 1'b1; endret <= 6'd63; st <= C_END; end
                else begin tmo <= tmo + 24'd1; st <= W_BUSY; end
            end

            6'd63: begin op_busy <= 1'b0; op_done <= 1'b1; st <= IDLE; end    // common operation exit
            default: st <= IDLE;
            endcase
        end
    end
endmodule
