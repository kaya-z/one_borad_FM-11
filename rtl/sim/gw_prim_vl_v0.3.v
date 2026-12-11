// gw_prim_vl_v0.3.v  版: 0.3  作成: 2026-12-11  ライセンス: MIT
// v0.2 からの変更: GW_REALCLK を定義すると、CLKDIV（DIV_MODE 5、pclk 用）の出力を試験台が駆動する sim_top.pclk_ext にする。
//   理由: v0.2 までは rPLL が全出力 = CLKIN のスタブで、pclk = sys54/5（10.8 MHz、sys54 と位相固定）だった。
//   実機の pclk は 25.2 MHz（126 MHz の 5 分周）で、sys54 との比は 7:15。映像と CPU の SDRAM 要求の重なり方を実機に近づけ、
//   位相を変えて試すため、試験台（tb_tn20k_vl_v0.3.cpp）が pclk を 1.323 ns 刻みの位相で直接与える。GW_REALCLK なしなら v0.2 と同じ。
// v0.3 の追加: SDPB で、同じエッジに A 側の書き込みと B 側の読み出し（CEB）があり、番地が重ならない場合を "RWD" として数える
//   （"RWD <インスタンス> n=<件数> cyc=<..> wa=<書き込みビット番地> ra=<読み出しビット番地>" を 1, 2, 4, ... 件目に表示）。
//   目的: UG285 の「同じ番地」が論理番地ではなく物理的な行の意味だった場合に備え、違う番地の同時読み書きがどの RAM で起きるかを知る。
// gw_prim_vl_v0.2.v  版: 0.2  作成: 2026-12-10  ライセンス: MIT
// v0.1 からの変更: SDPB に同番地の読み書き衝突の検出と、衝突時の読み出し値の切り替えを追加。
//   根拠: Gowin UG285-1.3.7E §3.3 注 [1]「同じ番地への読み出しと書き込みを同時に行ってはならない」（結果は保証されない）。
//   検出: 同じクロック・エッジで、A 側の書き込みビットと B 側の読み出しビットが同じ番地に重なったら衝突とする。
//     件数が 1, 2, 4, 8, ... になるたびに "COLL <インスタンス> n=<件数> cyc=<CLKB の立ち上がり回数>" を表示する。
//   +GWCOLL=<モード>: 衝突したビットの読み出し値。0 = 書き込み前の値（v0.1 と同じ。既定）、1 = 書き込む値、2 = 書き込み前の値の反転。
//     実機の値は不定なので、1・2 でも RTL と同じ動作になれば、その衝突の読み出し値は使われていない（設計が不定値に依存していない）と言える。
//   注: CLKA と CLKB が別クロック（行バッファ gbuf など）の場合、このモデルでは両クロックの立ち上がりが重なるので衝突として数えるが、実機の同時性とは別物。
// Gowin GW2A プリミティブの Verilator 用・遅延ゼロの機能モデル（配置配線後ネットリスト fm11.vo と RTL の tn20k_top を同じ試験台で動かすため）。
// 基準: Gowin 1.9.11.03 の /usr/local/IDE/simlib/gw2a/prim_sim.v。論理・記憶素子はその動作をそのまま写した。
//   prim_sim.v をそのまま使えない理由: 手続き的 assign/deassign と階層参照 GSR.GSRO を Verilator が扱えない。
//   GSR（全体リセット）は使わない（GSRI は常に 1 = 解除。電源投入時の値は INIT）。
// 写していない範囲（fm11.vo で使っていないもの）:
//   BSRAM の READ_MODE=1（パイプライン）、RESET_MODE="ASYNC"、SDPB/SP の 16 ビット幅、SP の WRITE_MODE 00/01（fm11.vo は SP 1 個で 2'b10）、
//   MULT9X9 の BREG/OUT_REG/PIPE_REG/符号付き/SIA・SIB 選択（fm11.vo は AREG=1 のみ、符号なし、ASEL/BSEL=0）。使われたら $error で止める。
// クロック系は機能モデル（スタブ）: rPLL は CLKOUT = CLKOUTP = CLKIN、LOCK = 1。CLKDIV は 5 分周。OSER10 は 0 を出す。
//   これらは試験台で同じ 1 本のクロックを与える前提（遅延ゼロの機能比較なので位相は扱わない）。
`timescale 1ns/1ps
// ---------------- 組み合わせ ----------------
module LUT1 (output F, input I0);                         parameter INIT = 2'h0;    assign F = INIT[I0]; endmodule
module LUT2 (output F, input I0, I1);                     parameter INIT = 4'h0;    assign F = INIT[{I1, I0}]; endmodule
module LUT3 (output F, input I0, I1, I2);                 parameter INIT = 8'h00;   assign F = INIT[{I2, I1, I0}]; endmodule
module LUT4 (output F, input I0, I1, I2, I3);             parameter INIT = 16'h0000; assign F = INIT[{I3, I2, I1, I0}]; endmodule
module MUX2_LUT5 (output O, input I0, I1, S0); assign O = S0 ? I1 : I0; endmodule
module MUX2_LUT6 (output O, input I0, I1, S0); assign O = S0 ? I1 : I0; endmodule
module MUX2_LUT7 (output O, input I0, I1, S0); assign O = S0 ? I1 : I0; endmodule
module MUX2_LUT8 (output O, input I0, I1, S0); assign O = S0 ? I1 : I0; endmodule
module INV  (output O, input I); assign O = ~I; endmodule
module IBUF (output O, input I); assign O = I; endmodule
module OBUF (output O, input I); assign O = I; endmodule
module GND  (output G); assign G = 1'b0; endmodule
module VCC  (output V); assign V = 1'b1; endmodule
module GSR  (input GSRI); endmodule
module TLVDS_OBUF (output O, OB, input I); assign O = I; assign OB = ~I; endmodule
// IOBUF: OEN = 1 で高インピーダンス（prim_sim: bufif0 IB (IO, I, OEN)、buf OB (O, IO)）
module IOBUF (output O, inout IO, input I, OEN); assign IO = OEN ? 1'bz : I; assign O = IO; endmodule
// ALU（prim_sim と同じ式。SUM = S ^ CIN、COUT = S ? CIN : C）
module ALU (output SUM, COUT, input I0, I1, I3, CIN);
    parameter ALU_MODE = 0;
    reg S, C;
    always @* begin
        case (ALU_MODE)
            0: begin S = I0 ^ I1;  C = I0; end            // ADD
            1: begin S = I0 ^ ~I1; C = I0; end            // SUB
            2: begin S = I3 ? I0 ^ I1 : I0 ^ ~I1; C = I0; end   // ADDSUB
            3: begin S = I0 ^ ~I1; C = 1'b1; end          // NE
            4: begin S = I0 ^ ~I1; C = I0; end            // GE
            5: begin S = ~I0 ^ I1; C = I1; end            // LE
            6: begin S = I0;  C = 1'b0; end               // CUP
            7: begin S = ~I0; C = 1'b1; end               // CDN
            8: begin S = I3 ? I0 : ~I0; C = I0; end       // CUPCDN
            9: begin S = I0 & I1; C = I0 & I1; end        // MULT
            default: begin S = 1'b0; C = 1'b0; end
        endcase
    end
    assign SUM = S ^ CIN; assign COUT = S ? CIN : C;
endmodule
// ---------------- フリップフロップ（INIT = 電源投入時の値） ----------------
module DFF   (output reg Q, input D, CLK);                 parameter INIT = 1'b0; initial Q = INIT; always @(posedge CLK) Q <= D; endmodule
module DFFE  (output reg Q, input D, CLK, CE);             parameter INIT = 1'b0; initial Q = INIT; always @(posedge CLK) if (CE) Q <= D; endmodule
module DFFR  (output reg Q, input D, CLK, RESET);          parameter INIT = 1'b0; initial Q = INIT; always @(posedge CLK) if (RESET) Q <= 1'b0; else Q <= D; endmodule
module DFFRE (output reg Q, input D, CLK, CE, RESET);      parameter INIT = 1'b0; initial Q = INIT; always @(posedge CLK) if (RESET) Q <= 1'b0; else if (CE) Q <= D; endmodule
module DFFS  (output reg Q, input D, CLK, SET);            parameter INIT = 1'b1; initial Q = INIT; always @(posedge CLK) if (SET) Q <= 1'b1; else Q <= D; endmodule
module DFFSE (output reg Q, input D, CLK, CE, SET);        parameter INIT = 1'b1; initial Q = INIT; always @(posedge CLK) if (SET) Q <= 1'b1; else if (CE) Q <= D; endmodule
module DFFC  (output reg Q, input D, CLK, CLEAR);          parameter INIT = 1'b0; initial Q = INIT; always @(posedge CLK or posedge CLEAR) if (CLEAR) Q <= 1'b0; else Q <= D; endmodule
module DFFCE (output reg Q, input D, CLK, CE, CLEAR);      parameter INIT = 1'b0; initial Q = INIT; always @(posedge CLK or posedge CLEAR) if (CLEAR) Q <= 1'b0; else if (CE) Q <= D; endmodule
module DFFP  (output reg Q, input D, CLK, PRESET);         parameter INIT = 1'b1; initial Q = INIT; always @(posedge CLK or posedge PRESET) if (PRESET) Q <= 1'b1; else Q <= D; endmodule
module DFFPE (output reg Q, input D, CLK, CE, PRESET);     parameter INIT = 1'b1; initial Q = INIT; always @(posedge CLK or posedge PRESET) if (PRESET) Q <= 1'b1; else if (CE) Q <= D; endmodule
// ---------------- 分散 RAM（非同期読み出し、同期書き込み） ----------------
module RAM16S4 (output [3:0] DO, input [3:0] DI, input [3:0] AD, input WRE, CLK);
    parameter INIT_0 = 16'h0000; parameter INIT_1 = 16'h0000; parameter INIT_2 = 16'h0000; parameter INIT_3 = 16'h0000;
    reg [15:0] m0 = INIT_0, m1 = INIT_1, m2 = INIT_2, m3 = INIT_3;
    assign DO = {m3[AD], m2[AD], m1[AD], m0[AD]};
    always @(posedge CLK) if (WRE) begin m0[AD] <= DI[0]; m1[AD] <= DI[1]; m2[AD] <= DI[2]; m3[AD] <= DI[3]; end
endmodule
module RAM16SDP4 (output [3:0] DO, input [3:0] DI, input [3:0] WAD, RAD, input WRE, CLK);
    parameter INIT_0 = 16'h0000; parameter INIT_1 = 16'h0000; parameter INIT_2 = 16'h0000; parameter INIT_3 = 16'h0000;
    reg [15:0] m0 = INIT_0, m1 = INIT_1, m2 = INIT_2, m3 = INIT_3;
    assign DO = {m3[RAD], m2[RAD], m1[RAD], m0[RAD]};
    always @(posedge CLK) if (WRE) begin m0[WAD] <= DI[0]; m1[WAD] <= DI[1]; m2[WAD] <= DI[2]; m3[WAD] <= DI[3]; end
endmodule
// ---------------- BSRAM 共通の初期値（INIT_RAM_00 が下位） ----------------
`define GW_INIT_PARAMS(W) \
    parameter [W-1:0] INIT_RAM_00 = 0, INIT_RAM_01 = 0, INIT_RAM_02 = 0, INIT_RAM_03 = 0, INIT_RAM_04 = 0, INIT_RAM_05 = 0, INIT_RAM_06 = 0, INIT_RAM_07 = 0, \
                      INIT_RAM_08 = 0, INIT_RAM_09 = 0, INIT_RAM_0A = 0, INIT_RAM_0B = 0, INIT_RAM_0C = 0, INIT_RAM_0D = 0, INIT_RAM_0E = 0, INIT_RAM_0F = 0, \
                      INIT_RAM_10 = 0, INIT_RAM_11 = 0, INIT_RAM_12 = 0, INIT_RAM_13 = 0, INIT_RAM_14 = 0, INIT_RAM_15 = 0, INIT_RAM_16 = 0, INIT_RAM_17 = 0, \
                      INIT_RAM_18 = 0, INIT_RAM_19 = 0, INIT_RAM_1A = 0, INIT_RAM_1B = 0, INIT_RAM_1C = 0, INIT_RAM_1D = 0, INIT_RAM_1E = 0, INIT_RAM_1F = 0, \
                      INIT_RAM_20 = 0, INIT_RAM_21 = 0, INIT_RAM_22 = 0, INIT_RAM_23 = 0, INIT_RAM_24 = 0, INIT_RAM_25 = 0, INIT_RAM_26 = 0, INIT_RAM_27 = 0, \
                      INIT_RAM_28 = 0, INIT_RAM_29 = 0, INIT_RAM_2A = 0, INIT_RAM_2B = 0, INIT_RAM_2C = 0, INIT_RAM_2D = 0, INIT_RAM_2E = 0, INIT_RAM_2F = 0, \
                      INIT_RAM_30 = 0, INIT_RAM_31 = 0, INIT_RAM_32 = 0, INIT_RAM_33 = 0, INIT_RAM_34 = 0, INIT_RAM_35 = 0, INIT_RAM_36 = 0, INIT_RAM_37 = 0, \
                      INIT_RAM_38 = 0, INIT_RAM_39 = 0, INIT_RAM_3A = 0, INIT_RAM_3B = 0, INIT_RAM_3C = 0, INIT_RAM_3D = 0, INIT_RAM_3E = 0, INIT_RAM_3F = 0;
`define GW_INIT_CAT {INIT_RAM_3F, INIT_RAM_3E, INIT_RAM_3D, INIT_RAM_3C, INIT_RAM_3B, INIT_RAM_3A, INIT_RAM_39, INIT_RAM_38, INIT_RAM_37, INIT_RAM_36, INIT_RAM_35, INIT_RAM_34, \
    INIT_RAM_33, INIT_RAM_32, INIT_RAM_31, INIT_RAM_30, INIT_RAM_2F, INIT_RAM_2E, INIT_RAM_2D, INIT_RAM_2C, INIT_RAM_2B, INIT_RAM_2A, INIT_RAM_29, INIT_RAM_28, \
    INIT_RAM_27, INIT_RAM_26, INIT_RAM_25, INIT_RAM_24, INIT_RAM_23, INIT_RAM_22, INIT_RAM_21, INIT_RAM_20, INIT_RAM_1F, INIT_RAM_1E, INIT_RAM_1D, INIT_RAM_1C, \
    INIT_RAM_1B, INIT_RAM_1A, INIT_RAM_19, INIT_RAM_18, INIT_RAM_17, INIT_RAM_16, INIT_RAM_15, INIT_RAM_14, INIT_RAM_13, INIT_RAM_12, INIT_RAM_11, INIT_RAM_10, \
    INIT_RAM_0F, INIT_RAM_0E, INIT_RAM_0D, INIT_RAM_0C, INIT_RAM_0B, INIT_RAM_0A, INIT_RAM_09, INIT_RAM_08, INIT_RAM_07, INIT_RAM_06, INIT_RAM_05, INIT_RAM_04, \
    INIT_RAM_03, INIT_RAM_02, INIT_RAM_01, INIT_RAM_00}
// 幅 1..32 の読み出し語の位置（prim_sim: addr = {AD[13:k], k 個の 0}、ビット幅 W の語を addr から読む）
// SDPB: A 側書き込み（CLKA）、B 側読み出し（CLKB、READ_MODE=0 = 出力レジスタ 1 段）
module SDPB (output [31:0] DO, input [31:0] DI, input [2:0] BLKSELA, BLKSELB, input [13:0] ADA, ADB, input CLKA, CLKB, CEA, CEB, OCE, RESETA, RESETB);
    parameter READ_MODE = 1'b0; parameter BIT_WIDTH_0 = 32; parameter BIT_WIDTH_1 = 32; parameter BLK_SEL_0 = 3'b000; parameter BLK_SEL_1 = 3'b000; parameter RESET_MODE = "SYNC";
    `GW_INIT_PARAMS(256)
    reg [16383:0] mem = `GW_INIT_CAT;
    localparam integer LA = (BIT_WIDTH_0 == 1) ? 0 : (BIT_WIDTH_0 == 2) ? 1 : (BIT_WIDTH_0 == 4) ? 2 : (BIT_WIDTH_0 == 8) ? 3 : (BIT_WIDTH_0 == 16) ? 4 : 5;
    localparam integer LB = (BIT_WIDTH_1 == 1) ? 0 : (BIT_WIDTH_1 == 2) ? 1 : (BIT_WIDTH_1 == 4) ? 2 : (BIT_WIDTH_1 == 8) ? 3 : (BIT_WIDTH_1 == 16) ? 4 : 5;
    initial if (READ_MODE != 1'b0 || RESET_MODE != "SYNC" || BIT_WIDTH_0 == 16 || BIT_WIDTH_1 == 16) $error("SDPB: 未対応の設定");
    wire [13:0] aa = (ADA >> LA) << LA; wire [13:0] ab = (ADB >> LB) << LB;
    reg [31:0] bp = 32'd0; assign DO = bp;
    integer i, k; integer coll_mode = 0; reg [63:0] ncoll = 0, ncyc = 0, nshow = 1, nrwd = 0, nrshow = 1; reg hit, ob, wb;
    initial if (!$value$plusargs("GWCOLL=%d", coll_mode)) coll_mode = 0;
    wire wr = CEA && BLKSELA == BLK_SEL_0;
    always @(posedge CLKA) if (wr) begin
        if (BIT_WIDTH_0 == 32) begin for (i = 0; i < 32; i = i + 1) if (ADA[i / 8]) mem[aa + i] <= DI[i]; end
        else for (i = 0; i < BIT_WIDTH_0; i = i + 1) mem[aa + i] <= DI[i];
    end
    always @(posedge CLKB) begin
        ncyc <= ncyc + 64'd1;
        if (RESETB) bp <= 32'd0;
        else if (CEB && BLKSELB == BLK_SEL_1) begin
            hit = 1'b0;
            for (i = 0; i < BIT_WIDTH_1; i = i + 1) begin
                ob = mem[ab + i]; k = ab + i - aa;
                wb = CLKA && wr && k >= 0 && k < BIT_WIDTH_0 && (BIT_WIDTH_0 != 32 || ADA[k / 8]);   // このビットが同じエッジで書かれる
                if (wb) hit = 1'b1;
                bp[i] <= !wb ? ob : (coll_mode == 1) ? DI[k] : (coll_mode == 2) ? ~ob : ob;
            end
            if (hit) begin
                ncoll <= ncoll + 64'd1;
                if (ncoll + 64'd1 == nshow) begin $display("COLL %m n=%0d cyc=%0d mode=%0d", ncoll + 64'd1, ncyc, coll_mode); nshow <= nshow << 1; end
            end else if (CLKA && wr) begin
                nrwd <= nrwd + 64'd1;
                if (nrwd + 64'd1 == nrshow) begin $display("RWD %m n=%0d cyc=%0d wa=%0d ra=%0d", nrwd + 64'd1, ncyc, aa, ab); nrshow <= nrshow << 1; end
            end
        end
    end
endmodule
// SP: 単一ポート。WRITE_MODE=2'b10（read-before-write）: 書き込みサイクルの出力は書き込み前の値
module SP (output [31:0] DO, input [31:0] DI, input [2:0] BLKSEL, input [13:0] AD, input WRE, CLK, CE, OCE, RESET);
    parameter READ_MODE = 1'b0; parameter WRITE_MODE = 2'b00; parameter BIT_WIDTH = 32; parameter BLK_SEL = 3'b000; parameter RESET_MODE = "SYNC";
    `GW_INIT_PARAMS(256)
    reg [16383:0] mem = `GW_INIT_CAT;
    localparam integer LA = (BIT_WIDTH == 1) ? 0 : (BIT_WIDTH == 2) ? 1 : (BIT_WIDTH == 4) ? 2 : (BIT_WIDTH == 8) ? 3 : (BIT_WIDTH == 16) ? 4 : 5;
    initial if (READ_MODE != 1'b0 || RESET_MODE != "SYNC" || WRITE_MODE != 2'b10 || BIT_WIDTH > 8) $error("SP: 未対応の設定");
    wire [13:0] a = (AD >> LA) << LA;
    reg [31:0] bp = 32'd0; assign DO = bp;
    integer i;
    always @(posedge CLK) begin
        if (CE && BLKSEL == BLK_SEL && WRE) for (i = 0; i < BIT_WIDTH; i = i + 1) mem[a + i] <= DI[i];
        if (RESET) bp <= 32'd0; else if (CE && BLKSEL == BLK_SEL) for (i = 0; i < BIT_WIDTH; i = i + 1) bp[i] <= mem[a + i];   // 2'b10: 旧値を出す（読み出しも書き込みも同じ）
    end
endmodule
module pROM (output [31:0] DO, input [13:0] AD, input CLK, CE, OCE, RESET);
    parameter READ_MODE = 1'b0; parameter BIT_WIDTH = 32; parameter RESET_MODE = "SYNC";
    `GW_INIT_PARAMS(256)
    reg [16383:0] mem = `GW_INIT_CAT;
    localparam integer LA = (BIT_WIDTH == 1) ? 0 : (BIT_WIDTH == 2) ? 1 : (BIT_WIDTH == 4) ? 2 : (BIT_WIDTH == 8) ? 3 : (BIT_WIDTH == 16) ? 4 : 5;
    initial if (READ_MODE != 1'b0 || RESET_MODE != "SYNC") $error("pROM: 未対応の設定");
    wire [13:0] a = (AD >> LA) << LA;
    reg [31:0] bp = 32'd0; assign DO = bp;
    integer i;
    always @(posedge CLK) if (RESET) bp <= 32'd0; else if (CE) for (i = 0; i < BIT_WIDTH; i = i + 1) bp[i] <= mem[a + i];
endmodule
// pROMX9: 9 ビット幅のとき addr = AD[13:3] * 9（prim_sim と同じ）
module pROMX9 (output [35:0] DO, input [13:0] AD, input CLK, CE, OCE, RESET);
    parameter READ_MODE = 1'b0; parameter BIT_WIDTH = 36; parameter RESET_MODE = "SYNC";
    `GW_INIT_PARAMS(288)
    reg [18431:0] mem = `GW_INIT_CAT;
    initial if (READ_MODE != 1'b0 || RESET_MODE != "SYNC" || BIT_WIDTH != 9) $error("pROMX9: 未対応の設定");
    wire [14:0] a = AD[13:3] * 15'd9;
    reg [35:0] bp = 36'd0; assign DO = bp;
    integer i;
    always @(posedge CLK) if (RESET) bp <= 36'd0; else if (CE) for (i = 0; i < 9; i = i + 1) bp[i] <= mem[a + i];
endmodule
// MULT9X9: AREG=1（A を CE 付きで登録、RESET 同期）、B は直結、符号なし、出力は組み合わせ
module MULT9X9 (output [17:0] DOUT, output [8:0] SOA, SOB, input [8:0] A, SIA, B, SIB, input ASEL, BSEL, ASIGN, BSIGN, CLK, CE, RESET);
    parameter AREG = 1'b0; parameter BREG = 1'b0; parameter OUT_REG = 1'b0; parameter PIPE_REG = 1'b0; parameter ASIGN_REG = 1'b0; parameter BSIGN_REG = 1'b0; parameter SOA_REG = 1'b0; parameter MULT_RESET_MODE = "SYNC";
    initial if (AREG != 1'b1 || BREG != 1'b0 || OUT_REG != 1'b0 || PIPE_REG != 1'b0 || SOA_REG != 1'b0 || MULT_RESET_MODE != "SYNC") $error("MULT9X9: 未対応の設定");
    reg [8:0] ar = 9'd0;
    always @(posedge CLK) if (RESET) ar <= 9'd0; else if (CE) ar <= A;
    always @* if (ASEL || BSEL || ASIGN || BSIGN) $error("MULT9X9: 符号付き・SIA/SIB は未対応");
    assign DOUT = {9'd0, ar} * {9'd0, B}; assign SOA = ar; assign SOB = B;
endmodule
// ---------------- クロック系（機能スタブ） ----------------
module rPLL (output CLKOUT, CLKOUTP, CLKOUTD, CLKOUTD3, output reg LOCK, input CLKIN, CLKFB, input [5:0] FBDSEL, IDSEL, ODSEL, input [3:0] DUTYDA, PSDA, FDLY, input RESET, RESET_P);
    parameter FCLKIN = "100.0"; parameter DYN_IDIV_SEL = "false"; parameter IDIV_SEL = 0; parameter DYN_FBDIV_SEL = "false"; parameter FBDIV_SEL = 0; parameter DYN_ODIV_SEL = "false"; parameter ODIV_SEL = 8;
    parameter PSDA_SEL = "0000"; parameter DYN_DA_EN = "false"; parameter DUTYDA_SEL = "1000"; parameter CLKOUT_FT_DIR = 1'b1; parameter CLKOUTP_FT_DIR = 1'b1; parameter CLKOUT_DLY_STEP = 0; parameter CLKOUTP_DLY_STEP = 0;
    parameter CLKFB_SEL = "internal"; parameter CLKOUT_BYPASS = "false"; parameter CLKOUTP_BYPASS = "false"; parameter CLKOUTD_BYPASS = "false"; parameter DYN_SDIV_SEL = 2; parameter CLKOUTD_SRC = "CLKOUT"; parameter CLKOUTD3_SRC = "CLKOUT"; parameter DEVICE = "GW2A-18";
    assign CLKOUT = CLKIN; assign CLKOUTP = CLKIN; assign CLKOUTD = CLKIN; assign CLKOUTD3 = CLKIN;
    reg [3:0] lc = 4'd0; initial LOCK = 1'b0;
    always @(posedge CLKIN) begin if (lc != 4'd15) lc <= lc + 4'd1; LOCK <= (lc == 4'd15); end
endmodule
`ifdef GW_REALCLK
module CLKDIV (output CLKOUT, input CALIB, HCLKIN, RESETN);
    parameter DIV_MODE = "2"; parameter GSREN = "false";
    assign CLKOUT = sim_top.pclk_ext;
endmodule
`else
module CLKDIV (output reg CLKOUT, input CALIB, HCLKIN, RESETN);
    parameter DIV_MODE = "2"; parameter GSREN = "false";
    reg [2:0] c = 3'd0; initial CLKOUT = 1'b0;
    always @(posedge HCLKIN) if (!RESETN) begin c <= 3'd0; CLKOUT <= 1'b0; end else if (c == 3'd4) begin c <= 3'd0; CLKOUT <= 1'b1; end else begin c <= c + 3'd1; if (c == 3'd1) CLKOUT <= 1'b0; end
endmodule
`endif
module OSER10 (output Q, input D0, D1, D2, D3, D4, D5, D6, D7, D8, D9, PCLK, FCLK, RESET);
    parameter GSREN = "false"; parameter LSREN = "true";
    assign Q = 1'b0;
endmodule
