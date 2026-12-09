// tn20k_top_v0.1.sv  版: 0.1  作成: 2026-12-06  ライセンス: MIT
// Tang Nano 20K（GW2AR-18C）実機用トップ（段階 4）。クロック生成（rPLL 2 個）、HDMI（TMDS シリアライザ OSER10 + ELVDS_OBUF）、内蔵 SDRAM ピン、SD カード、リセットを fm11_main_top に接続する。
// クロック: 27 MHz → PLL1: 54 MHz（システム）+ 位相をずらした 54 MHz（SDRAM クロック）、PLL2: 126 MHz（TMDS 直列）→ CLKDIV /5 = 25.2 MHz（pclk）。
// 【未確認・未実装】
//   - ピン割り当て（tn20k_v0.1.cst は未作成。公式回路図/公式 CST が必要）。内蔵 SDRAM のポート名 O_sdram_* / IO_sdram_dq は Gowin の内蔵 SDRAM の慣用名（要確認）。
//   - SDRAM クロックの位相（SDRAM_PSDA）は仮。実機で調整する。
//   - ローダ・モード（メイン CPU がローダ ROM を走らせる経路）は未実装のため、ld_* は 0 に固定してある。このままでは ROM が入らず起動しない（ローダ・モード結合が別途必要）。
//   - dip（$FD23）は定数。キーボード/RS232C/漢字 ROM のポートは未接続（fm11_main_top 側が未実装）。
`timescale 1ns/1ps
module tn20k_top #(parameter SDRAM_PSDA = "1000", parameter [7:0] DIP_INIT = 8'hBF)(
    input  wire clk27, input wire rst_btn_n,
    // HDMI（TMDS）
    output wire tmds_clk_p, tmds_clk_n, output wire [2:0] tmds_d_p, tmds_d_n,
    // 内蔵 SDRAM（64 Mbit、32 ビット）
    output wire O_sdram_clk, O_sdram_cke, O_sdram_cs_n, O_sdram_cas_n, O_sdram_ras_n, O_sdram_wen_n, output wire [3:0] O_sdram_dqm, output wire [10:0] O_sdram_addr, output wire [1:0] O_sdram_ba, inout wire [31:0] IO_sdram_dq,
    // microSD（SPI モード）
    output wire sd_sck, sd_mosi, sd_cs_n, input wire sd_miso,
    output wire buzzer);
    // ---------------- クロック ----------------
    wire sys54, sdclk54, lock1, clk126, lock2, pclk;
    rPLL #(.FCLKIN("27"), .IDIV_SEL(0), .FBDIV_SEL(1), .ODIV_SEL(16), .DEVICE("GW2AR-18C"), .CLKFB_SEL("internal"), .DYN_SDIV_SEL(2), .PSDA_SEL(SDRAM_PSDA),
           .DUTYDA_SEL("1000"), .CLKOUT_FT_DIR(1'b1), .CLKOUTP_FT_DIR(1'b1), .CLKOUT_DLY_STEP(0), .CLKOUTP_DLY_STEP(0), .CLKOUTD_SRC("CLKOUT"), .CLKOUTD3_SRC("CLKOUT"))
        pll1(.CLKIN(clk27), .CLKFB(1'b0), .RESET(1'b0), .RESET_P(1'b0), .FBDSEL(6'b0), .IDSEL(6'b0), .ODSEL(6'b0), .PSDA(4'b0), .DUTYDA(4'b0), .FDLY(4'b0),
             .CLKOUT(sys54), .CLKOUTP(sdclk54), .CLKOUTD(), .CLKOUTD3(), .LOCK(lock1));
    rPLL #(.FCLKIN("27"), .IDIV_SEL(2), .FBDIV_SEL(13), .ODIV_SEL(4), .DEVICE("GW2AR-18C"), .CLKFB_SEL("internal"), .DYN_SDIV_SEL(2), .PSDA_SEL("0000"))
        pll2(.CLKIN(clk27), .CLKFB(1'b0), .RESET(1'b0), .RESET_P(1'b0), .FBDSEL(6'b0), .IDSEL(6'b0), .ODSEL(6'b0), .PSDA(4'b0), .DUTYDA(4'b0), .FDLY(4'b0),
             .CLKOUT(clk126), .CLKOUTP(), .CLKOUTD(), .CLKOUTD3(), .LOCK(lock2));
    CLKDIV #(.DIV_MODE("5"), .GSREN("false")) cdiv(.CLKOUT(pclk), .HCLKIN(clk126), .RESETN(lock2), .CALIB(1'b0));
    // ---------------- リセット（システム・クロックに同期）----------------
    reg [3:0] rs; wire rst_in = rst_btn_n & lock1 & lock2;
    always @(posedge sys54 or negedge rst_in) if (!rst_in) rs <= 4'b0000; else rs <= {rs[2:0], 1'b1};
    wire rst_n = rs[3];
    // ---------------- 本体 ----------------
    wire [9:0] tb, tg, tr; wire sdoe; wire [31:0] sdo; wire sd_cke; wire [15:0] cpu_pc, sub_pc; wire cpu_unimpl, sub_unimpl;
    wire [7:0] ld_dout, ldr_status; wire hs, vs, de, fr, ldr_done, mdc_irq, ptm_irq, ptm_o1, main_firq, beep, sdram_ready, w_ovr;
    fm11_main_top #(.CE_PERIOD(27), .CLKS_PER_US(54), .FDC_FAST(0), .SDRAM_INIT(10800)) core(
        .clk(sys54), .rst_n(rst_n), .dip(DIP_INIT),
        .sd_cke(sd_cke), .sd_cs_n(O_sdram_cs_n), .sd_ras_n(O_sdram_ras_n), .sd_cas_n(O_sdram_cas_n), .sd_we_n(O_sdram_wen_n), .sd_ba(O_sdram_ba), .sd_a(O_sdram_addr), .sd_dqm(O_sdram_dqm),
        .sd_dq_o(sdo), .sd_dq_oe(sdoe), .sd_dq_i(IO_sdram_dq), .sdram_ready(sdram_ready), .w_overrun(w_ovr),
        .ld_sel(1'b0), .ld_we(1'b0), .ld_addr(8'd0), .ld_din(8'd0), .ld_dout(ld_dout),
        .sck(sd_sck), .mosi(sd_mosi), .miso(sd_miso), .cs_n(sd_cs_n),
        .ldr_done(ldr_done), .ldr_status(ldr_status), .mdc_irq(mdc_irq), .ptm_irq_o(ptm_irq), .ptm_o1(ptm_o1), .buzzer(buzzer), .kbd_irq(1'b0),
        .pclk(pclk), .tmds_b(tb), .tmds_g(tg), .tmds_r(tr), .vid_hs(hs), .vid_vs(vs), .vid_de(de), .vid_frame(fr), .main_firq(main_firq), .beep(beep),
        .sub_pc(sub_pc), .sub_unimpl(sub_unimpl), .cpu_pc(cpu_pc), .cpu_unimpl(cpu_unimpl));
    assign O_sdram_cke = sd_cke; assign O_sdram_clk = sdclk54;
    assign IO_sdram_dq = sdoe ? sdo : 32'bz;
    // ---------------- TMDS シリアライザ ----------------
    wire [2:0] ser; wire serc; wire prst = ~lock2;
    OSER10 s0(.Q(ser[0]), .D0(tb[0]), .D1(tb[1]), .D2(tb[2]), .D3(tb[3]), .D4(tb[4]), .D5(tb[5]), .D6(tb[6]), .D7(tb[7]), .D8(tb[8]), .D9(tb[9]), .PCLK(pclk), .FCLK(clk126), .RESET(prst));
    OSER10 s1(.Q(ser[1]), .D0(tg[0]), .D1(tg[1]), .D2(tg[2]), .D3(tg[3]), .D4(tg[4]), .D5(tg[5]), .D6(tg[6]), .D7(tg[7]), .D8(tg[8]), .D9(tg[9]), .PCLK(pclk), .FCLK(clk126), .RESET(prst));
    OSER10 s2(.Q(ser[2]), .D0(tr[0]), .D1(tr[1]), .D2(tr[2]), .D3(tr[3]), .D4(tr[4]), .D5(tr[5]), .D6(tr[6]), .D7(tr[7]), .D8(tr[8]), .D9(tr[9]), .PCLK(pclk), .FCLK(clk126), .RESET(prst));
    OSER10 sc(.Q(serc), .D0(1'b1), .D1(1'b1), .D2(1'b1), .D3(1'b1), .D4(1'b1), .D5(1'b0), .D6(1'b0), .D7(1'b0), .D8(1'b0), .D9(1'b0), .PCLK(pclk), .FCLK(clk126), .RESET(prst));
    ELVDS_OBUF ob0(.I(ser[0]), .O(tmds_d_p[0]), .OB(tmds_d_n[0]));
    ELVDS_OBUF ob1(.I(ser[1]), .O(tmds_d_p[1]), .OB(tmds_d_n[1]));
    ELVDS_OBUF ob2(.I(ser[2]), .O(tmds_d_p[2]), .OB(tmds_d_n[2]));
    ELVDS_OBUF obc(.I(serc), .O(tmds_clk_p), .OB(tmds_clk_n));
endmodule
