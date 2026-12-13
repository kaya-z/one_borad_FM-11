// tn20k_top_v0.24.sv  版: 0.24（v0.23 から: fm11_main_top v0.35 = FM11.CFG の FDC_FAST。作成: 2026-12-13） / 旧 tn20k_top_v0.23.sv  版: 0.23（v0.22 から: fm11_main_top v0.34 を使う = ローダ v0.3（FAT セクタ・キャッシュ）。RTL の接続は v0.22 と同じ。2026-12-13）
// tn20k_top_v0.22.sv  版: 0.22（v0.21 から: FDC_FAST=1。FDC の待ち時間をなくし、SD 上の FD イメージの読み込みを速くする。2026-12-13）
// tn20k_top_v0.21.sv  版: 0.21（v0.20 から: top v0.31 / sub v0.13（二重読み照合）。s: 欄 = 不一致回数）
// tn20k_top_v0.20.sv  版: 0.20（v0.19 から: sub バス追跡ダンプ。キーボード UART の 0xFA で "[TR]"〜"[/TR]" を出す。top v0.30 / dbg_pc_tx v0.8 / sub v0.12 / kbd v0.6）
// tn20k_top_v0.19.sv  版: 0.19（v0.18 から: (1) 動的位相で DUTYDA を PSDA+8（mod 16）にしてデューティ 50% を保つ（UG286: 動的時の DutyCycle = (DUTYDA-PSDA) mod 16 / 16。v0.18 は DUTYDA=8 固定で PSDA 7/8/9 のデューティが 1/16・0・15/16 = 非対応だった）。(2) 既定位相を D（292.5 度）にする。core = main_top v0.28 / sdram_ctrl v0.6）
// tn20k_top_v0.18.sv  版: 0.18（v0.17 から: SDRAM クロック位相を実行中に変更可能にした（rPLL の動的位相 DYN_DA_EN）。キーボード UART に 0xE0-0xEF を送ると PSDA = 下位 4 ビットにしてシステムを約 20 ms リセット、0xFB はリセットだけ。JTAG で書き換えずに位相掃引・起動率試験をするため）
// tn20k_top_v0.17.sv  版: 0.17（v0.16 から: sdram_ctrl v0.5（DQ 入力を IOB レジスタで受ける）と SDRAM の入出力レジスタを IOB に置く P&R 設定に合わせて版を改める。PSDA は位相掃引で決める（既定は従来の "1000"）
// tn20k_top_v0.16.sv  版: 0.16（v0.15 から: 割り込み調査用に dbg_int を dbg_pc_tx v0.7 の " i:" で出力。top v0.26）
// tn20k_top_v0.15.sv  版: 0.15（v0.14 から: SDRAM クロック位相 PSDA_SEL を "1000" から "1100" に変更。映像の 8 ワード・バースト読みで一部ビットが隣のワードを取り込む不具合の修正。実測した良好範囲は 1001〜1111、中央の 1100 を採用）
// tn20k_top_v0.14.sv  版: 0.14（v0.13 から: 0xFC で映像の行バッファ gbuf を 16 進ダンプ。top v0.25 / dbg_pc_tx v0.6。グラフィック二重像の調査用）
// tn20k_top_v0.13.sv  版: 0.13（v0.12 から: 画面ダンプ。キーボード UART に 0xFD を送るとデバッグ UART に "[SCR]"〜"[/SCR]" でテキスト画面を出す。top v0.24 / dbg_pc_tx v0.5）
// v0.12a: アクセス LED は約 40 ms の短い引き延ばし（アクセスランプ風）、FDC はステータス ポーリングを除外
// tn20k_top_v0.12.sv  版: 0.12（v0.11 から: ローダ完了後の LED を動作表示に変更。LED5=FDC、LED4=HDD、LED3=サブ CPU、LED2=メイン CPU、LED1=SDRAM 準備完了、LED0=ハートビート。top v0.23）
// tn20k_top_v0.11.sv  版: 0.11（v0.10 から: コアを mc6809u v0.5 に変更するため版を改める。内容は同じ）
// tn20k_top_v0.10.sv  版: 0.10（v0.9 から: top v0.22）
// tn20k_top_v0.9.sv  版: 0.9（v0.8 から: top v0.21 の dbg_hw を dbg_pc_tx v0.4 で出力）
// tn20k_top_v0.8.sv  版: 0.8（v0.7 から: buzzer を beep_i2s 経由でオンボード MAX98357A（PA_EN 51、HP_DIN 54、HP_WS 55、HP_BCK 56）へ出力）
// tn20k_top_v0.7.sv  版: 0.7（v0.6 から: fm11_main_top v0.20 / dbg_pc_tx v0.3 / dbg_key）
// tn20k_top_v0.6.sv  版: 0.6（v0.5 から: fm11_main_top v0.19 の dbg_fdc を dbg_pc_tx v0.2 で出力）
// tn20k_top_v0.5.sv  版: 0.5（v0.4 から: デバッグ用に dbg_pc_tx を追加。PC の最小/最大を uart_tx（ピン 69、BL616 UART）へ出力。機能は v0.4 と同じ）
// tn20k_top_v0.4.sv  版: 0.4（v0.3 から: fm11_main_top v0.15。キーボード = BL616 UART 70、RS232C TX/RX を追加）/ 旧 0.3（v0.2 から: fm11_main_top v0.14（LOADER_EN=1。ローダ ROM が SD から ROM を読み込む）に対応。ld_* は内部、LED にローダ状態を表示）
// tn20k_top_v0.2.sv  版: 0.2（v0.1 から: <matenro> の Tang Nano 20K 実装（実機確認済みの hdmi_phy20.v / tn20k_pll.v / sdram_ctl.v / tn20k.cst）に合わせた: TLVDS_OBUF、CLKDIV の CALIB=1、rPLL の属性、ポート名、SDRAM は逆相クロック・CL2・BL1。ピンは tn20k_v0.2.cst）
// tn20k_top_v0.1.sv  版: 0.1  作成: 2026-12-06  ライセンス: MIT
// Tang Nano 20K（GW2AR-18C）実機用トップ（段階 4）。クロック生成（rPLL 2 個）、HDMI（TMDS シリアライザ OSER10 + TLVDS_OBUF）、内蔵 SDRAM ピン、SD カード、リセットを fm11_main_top に接続する。
// クロック: 27 MHz → PLL1: 54 MHz（システム）+ 位相をずらした 54 MHz（SDRAM クロック）、PLL2: 126 MHz（TMDS 直列）→ CLKDIV /5 = 25.2 MHz（pclk）。
// 【未確認・未実装】
//   - ピン割り当ては matenro の tn20k.cst / hdmi.cst の番号（Sipeed の公式例由来、matenro では実機確認済み）を流用。本設計での実機確認は未。内蔵 SDRAM は O_sdram_* / IO_sdram_dq（matenro と同じ名前、ピン制約なし）。
//   - SDRAM クロックは位相 180 度（PSDA "1000"、matenro で動作）。
//   - ローダ・モード（メイン CPU がローダ ROM を走らせる経路）は未実装のため、ld_* は 0 に固定してある。このままでは ROM が入らず起動しない（ローダ・モード結合が別途必要）。
//   - dip（$FD23）は定数。キーボード/RS232C/漢字 ROM のポートは未接続（fm11_main_top 側が未実装）。
`timescale 1ns/1ps
module tn20k_top #(parameter SDRAM_PSDA = "1101", parameter [3:0] SDRAM_PSDA_V = 4'b1101, parameter [7:0] DIP_INIT = 8'hBF)(
    input  wire sys_clk, input wire s1, input wire s2, output wire [5:0] led,   // s1 = リセット（押すと H）、led は負論理
    input wire hdmi_hpd,
    // HDMI（TMDS）
    output wire tmds_clk_p, tmds_clk_n, output wire [2:0] tmds_d_p, tmds_d_n,
    // 内蔵 SDRAM（64 Mbit、32 ビット）
    output wire O_sdram_clk, O_sdram_cke, O_sdram_cs_n, O_sdram_cas_n, O_sdram_ras_n, O_sdram_wen_n, output wire [3:0] O_sdram_dqm, output wire [10:0] O_sdram_addr, output wire [1:0] O_sdram_ba, inout wire [31:0] IO_sdram_dq,
    // microSD（SPI モード）
    output wire sd_clk, sd_mosi, sd_cs, input wire sd_miso,
    input wire uart_rx,                       // BL616 USB シリアル受信（キーボード）
    input wire rs_rx, output wire rs_tx, output wire uart_tx, output wire pa_en, output wire hp_bck, output wire hp_ws, output wire hp_din);     // RS232C ch0（TTL）
    // ---------------- クロック ----------------
    wire sys54, sdclk54, lock1, clk126, lock2, pclk;
    wire buzzer;
    reg [3:0] psda_r = SDRAM_PSDA_V;   // SDRAM クロック位相（動的。0xE0-0xEF で変更）
    rPLL #(.FCLKIN("27"), .DYN_IDIV_SEL("false"), .IDIV_SEL(0), .DYN_FBDIV_SEL("false"), .FBDIV_SEL(1), .DYN_ODIV_SEL("false"), .ODIV_SEL(16), .PSDA_SEL(SDRAM_PSDA), .DYN_DA_EN("true"), .DUTYDA_SEL("1000"),
           .CLKOUT_FT_DIR(1'b1), .CLKOUTP_FT_DIR(1'b1), .CLKOUT_DLY_STEP(0), .CLKOUTP_DLY_STEP(0), .CLKFB_SEL("internal"), .CLKOUT_BYPASS("false"), .CLKOUTP_BYPASS("false"), .CLKOUTD_BYPASS("false"),
           .DYN_SDIV_SEL(2), .CLKOUTD_SRC("CLKOUT"), .CLKOUTD3_SRC("CLKOUT"), .DEVICE("GW2AR-18C"))
        pll1(.CLKIN(sys_clk), .CLKFB(1'b0), .RESET(1'b0), .RESET_P(1'b0), .FBDSEL(6'b0), .IDSEL(6'b0), .ODSEL(6'b0), .PSDA(psda_r), .DUTYDA(psda_r + 4'd8), .FDLY(4'b1111),   // v0.19: デューティ 50%
             .CLKOUT(sys54), .CLKOUTP(sdclk54), .CLKOUTD(), .CLKOUTD3(), .LOCK(lock1));
    rPLL #(.FCLKIN("27"), .DYN_IDIV_SEL("false"), .IDIV_SEL(2), .DYN_FBDIV_SEL("false"), .FBDIV_SEL(13), .DYN_ODIV_SEL("false"), .ODIV_SEL(4), .PSDA_SEL("0000"), .DYN_DA_EN("false"), .DUTYDA_SEL("1000"),
           .CLKOUT_FT_DIR(1'b1), .CLKOUTP_FT_DIR(1'b1), .CLKOUT_DLY_STEP(0), .CLKOUTP_DLY_STEP(0), .CLKFB_SEL("internal"), .CLKOUT_BYPASS("false"), .CLKOUTP_BYPASS("false"), .CLKOUTD_BYPASS("false"),
           .DYN_SDIV_SEL(2), .CLKOUTD_SRC("CLKOUT"), .CLKOUTD3_SRC("CLKOUT"), .DEVICE("GW2AR-18C"))
        pll2(.CLKIN(sys_clk), .CLKFB(1'b0), .RESET(1'b0), .RESET_P(1'b0), .FBDSEL(6'b0), .IDSEL(6'b0), .ODSEL(6'b0), .PSDA(4'b0), .DUTYDA(4'b0), .FDLY(4'b1111),
             .CLKOUT(clk126), .CLKOUTP(), .CLKOUTD(), .CLKOUTD3(), .LOCK(lock2));
    CLKDIV #(.DIV_MODE("5"), .GSREN("false")) cdiv(.CLKOUT(pclk), .HCLKIN(clk126), .RESETN(lock2), .CALIB(1'b1));
    // ---------------- リセット（システム・クロックに同期）----------------
    // ---------------- 位相・ソフト・リセット制御（電源投入時だけ初期化。システム・リセットの外）----------------
    reg [20:0] srst = 21'd0; wire [7:0] cr_d; wire cr_v, cr_pe, cr_fe;
    uart_rx cr(.clk(sys54), .rst_n(lock1), .rx(uart_rx), .div(16'd468), .dl(2'd3), .pen(1'b0), .podd(1'b0), .data(cr_d), .valid(cr_v), .perr(cr_pe), .ferr(cr_fe));
    always @(posedge sys54) begin
        if (cr_v && cr_d[7:4] == 4'hE) begin psda_r <= cr_d[3:0]; srst <= 21'h1FFFFF; end
        else if (cr_v && cr_d == 8'hFB) srst <= 21'h1FFFFF;
        else if (srst != 0) srst <= srst - 21'd1;
    end
    reg [3:0] rs; wire rst_in = ~s1 & lock1 & lock2 & (srst == 0);
    always @(posedge sys54 or negedge rst_in) if (!rst_in) rs <= 4'b0000; else rs <= {rs[2:0], 1'b1};
    wire rst_n = rs[3];
    // ---------------- 本体 ----------------
    wire [9:0] tb, tg, tr; wire sdoe; wire [31:0] sdo; wire sd_cke; wire [15:0] cpu_pc, sub_pc; wire cpu_unimpl, sub_unimpl; wire [47:0] dbg_fdc; wire [31:0] dbg_key; wire [71:0] dbg_hw; wire [1:0] act; wire scr_req; wire gb_req; wire [7:0] gb_a; wire [23:0] gb_d; wire [47:0] dbg_int; wire tr_req; wire [6:0] tr_a, tr_wp; wire [31:0] tr_q; wire [7:0] scr_cols, scr_rows, scr_d; wire [10:0] scr_start, scr_a;
    wire [7:0] ld_dout, ldr_status; wire hs, vs, de, fr, ldr_done, mdc_irq, ptm_irq, ptm_o1, main_firq, beep, sdram_ready, w_ovr;
    fm11_main_top #(.CE_PERIOD(27), .CLKS_PER_US(54), .FDC_FAST(1), .SDRAM_INIT(10800)) core(
        .clk(sys54), .rst_n(rst_n), .dip(DIP_INIT),
        .sd_cke(sd_cke), .sd_cs_n(O_sdram_cs_n), .sd_ras_n(O_sdram_ras_n), .sd_cas_n(O_sdram_cas_n), .sd_we_n(O_sdram_wen_n), .sd_ba(O_sdram_ba), .sd_a(O_sdram_addr), .sd_dqm(O_sdram_dqm),
        .sd_dq_o(sdo), .sd_dq_oe(sdoe), .sd_dq_i(IO_sdram_dq), .sdram_ready(sdram_ready), .w_overrun(w_ovr),
        .ld_sel(1'b0), .ld_we(1'b0), .ld_addr(8'd0), .ld_din(8'd0), .ld_dout(ld_dout),   // LOADER_EN=1 なので未使用
        .sck(sd_clk), .mosi(sd_mosi), .miso(sd_miso), .cs_n(sd_cs),
        .ldr_done(ldr_done), .ldr_status(ldr_status), .mdc_irq(mdc_irq), .ptm_irq_o(ptm_irq), .ptm_o1(ptm_o1), .buzzer(buzzer), .kbd_rx(uart_rx), .rs_rxd(rs_rx), .rs_txd(rs_tx),
        .pclk(pclk), .tmds_b(tb), .tmds_g(tg), .tmds_r(tr), .vid_hs(hs), .vid_vs(vs), .vid_de(de), .vid_frame(fr), .main_firq(main_firq), .beep(beep),
        .sub_pc(sub_pc), .sub_unimpl(sub_unimpl), .cpu_pc(cpu_pc), .cpu_unimpl(cpu_unimpl), .dbg_fdc(dbg_fdc), .dbg_key(dbg_key), .dbg_hw(dbg_hw), .act(act), .scr_req(scr_req), .scr_cols(scr_cols), .scr_rows(scr_rows), .scr_start(scr_start), .scr_a(scr_a), .scr_d(scr_d), .gb_req(gb_req), .gb_a(gb_a), .gb_d(gb_d), .dbg_int(dbg_int), .tr_req(tr_req), .tr_a(tr_a), .tr_q(tr_q), .tr_wp(tr_wp));
    // ---------------- 動作 LED（ローダ完了後）----------------
    // 各アクセスを約 0.1 秒（2^23 クロック）引き延ばして点灯。メイン/サブ CPU は PC が変化している間だけ点灯（長く HALT/CWAI で PC が止まると消灯）。
    reg [22:0] st_f, st_h, st_s, st_m; reg [15:0] pm_q, ps_q; reg [25:0] hb;
    always @(posedge sys54 or negedge rst_n) if (!rst_n) begin st_f <= 0; st_h <= 0; st_s <= 0; st_m <= 0; pm_q <= 0; ps_q <= 0; hb <= 0; end else begin
        pm_q <= cpu_pc; ps_q <= sub_pc; hb <= hb + 26'd1;
        st_f <= act[0] ? 23'h1FFFFF : (st_f != 0 ? st_f - 23'd1 : 23'd0);
        st_h <= act[1] ? 23'h1FFFFF : (st_h != 0 ? st_h - 23'd1 : 23'd0);
        st_s <= (sub_pc != ps_q) ? 23'h1FFFFF : (st_s != 0 ? st_s - 23'd1 : 23'd0);
        st_m <= (cpu_pc != pm_q) ? 23'h1FFFFF : (st_m != 0 ? st_m - 23'd1 : 23'd0);
    end
    wire [5:0] led_run = {st_f != 0, st_h != 0, st_s != 0, st_m != 0, sdram_ready, hb[25]};   // LED5..LED0
    assign led = ~(ldr_done ? led_run : {ldr_status[1:0], ldr_done, sdram_ready, lock2, lock1});   // 負論理。ローダ中は下位 2 ビットに状態コード（01 実行中、02 SD 異常 …）。完了後は動作表示
    beep_i2s bz(.clk(sys54), .rst_n(rst_n), .gate(beep), .lvl(buzzer & ~beep), .pa_en(pa_en), .bck(hp_bck), .ws(hp_ws), .din(hp_din));
    dbg_pc_tx dbg(.clk(sys54), .rst_n(rst_n), .mpc(cpu_pc), .spc(sub_pc), .flg({sub_unimpl, cpu_unimpl, ldr_done, sdram_ready, 4'b0000}), .ex(dbg_fdc), .ex2(dbg_key), .ex3(dbg_hw), .ex4(dbg_int), .tr_req(tr_req), .tr_wp(tr_wp), .tr_a(tr_a), .tr_q(tr_q), .gb_req(gb_req), .gb_a(gb_a), .gb_d(gb_d), .scr_req(scr_req), .scr_cols(scr_cols), .scr_rows(scr_rows), .scr_start(scr_start), .scr_a(scr_a), .scr_d(scr_d), .tx(uart_tx));
    assign O_sdram_cke = sd_cke; assign O_sdram_clk = sdclk54;
    assign IO_sdram_dq = sdoe ? sdo : 32'bz;
    // ---------------- TMDS シリアライザ ----------------
    wire [2:0] ser; wire prst = ~lock2;
    OSER10 os0(.Q(ser[0]), .D0(tb[0]), .D1(tb[1]), .D2(tb[2]), .D3(tb[3]), .D4(tb[4]), .D5(tb[5]), .D6(tb[6]), .D7(tb[7]), .D8(tb[8]), .D9(tb[9]), .PCLK(pclk), .FCLK(clk126), .RESET(prst));
    OSER10 os1(.Q(ser[1]), .D0(tg[0]), .D1(tg[1]), .D2(tg[2]), .D3(tg[3]), .D4(tg[4]), .D5(tg[5]), .D6(tg[6]), .D7(tg[7]), .D8(tg[8]), .D9(tg[9]), .PCLK(pclk), .FCLK(clk126), .RESET(prst));
    OSER10 os2(.Q(ser[2]), .D0(tr[0]), .D1(tr[1]), .D2(tr[2]), .D3(tr[3]), .D4(tr[4]), .D5(tr[5]), .D6(tr[6]), .D7(tr[7]), .D8(tr[8]), .D9(tr[9]), .PCLK(pclk), .FCLK(clk126), .RESET(prst));
    TLVDS_OBUF ob0(.I(ser[0]), .O(tmds_d_p[0]), .OB(tmds_d_n[0]));
    TLVDS_OBUF ob1(.I(ser[1]), .O(tmds_d_p[1]), .OB(tmds_d_n[1]));
    TLVDS_OBUF ob2(.I(ser[2]), .O(tmds_d_p[2]), .OB(tmds_d_n[2]));
    TLVDS_OBUF obc(.I(pclk), .O(tmds_clk_p), .OB(tmds_clk_n));   // matenro 実績: クロックのペアは pclk を直接出す
endmodule
