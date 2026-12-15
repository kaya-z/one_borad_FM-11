// fm11_main_top_v0.37  版: 0.37（v0.36 から: メモリー・サイクルの短縮。案 A: B_PRES の pw 待ち（同期 BSRAM の読み出し用）を、SDRAM 行きのアクセスでは省き、
//   1 回目の B_PRES で mem_req を出す。案 B: B_MEM で SDRAM の応答を見た同じクロックに、cyc >= CE_PERIOD-1 なら ce を出す（B_CE を兼ねる）。
//   sdram_ports v0.6（案 C: 応答の 1 段飛ばし）と組で、SDRAM を読むサイクルの周期が max(27, busy + 14) → max(27, busy + 11) になる。
//   FM-11 のアーキテクチャ（メモリー・マップ、I/O、割り込み、DMA の手順）は変えない。設計: docs/FM11AD2P_memcycle_shorten_study_v0.1.md §3。作成: 2026-12-15）
// fm11_main_top_v0.36  版: 0.36（v0.35 から: メイン CPU のサイクル間隔の修正。v0.35 までは gap を B_WAIT1 の中でだけ数えたため、SDRAM の待ち（B_MEM）が 27 クロックの枠に入らず上乗せされ、E が実効約 1.1 MHz だった（実機 cpubusy 14 s、理論 7.9 s）。サブ（fm11_sub）と同じく、ce を出した時点から毎クロック数える cyc にし、B_CE で cyc >= CE_PERIOD-1 を待って ce を出す。周期 = max(CE_PERIOD, 処理 + メモリーの待ち)。作成: 2026-12-14）
// fm11_main_top_v0.35  版: 0.35（v0.34 から: FDC の FAST を FM11.CFG の FDC_FAST（cfg_flat[24]）で設定。ローダ ROM は loader_v0.4.hex。作成: 2026-12-13）
// fm11_main_top_v0.34  版: 0.34（v0.33 から: ローダ ROM を loader_v0.3.hex に変更。FAT セクタ・キャッシュで HD0.IMG のエクステント表作成を短縮。2026-12-13）
// fm11_main_top_v0.33  版: 0.33（v0.32 から: Z80 ボード v0.3（zclk 別領域。ワンボードでは zclk = clk）。割り込みはマザーバスの *IRQ9 に割り当て（mb_irq_n[9:0]、6809 の IRQ は 74LS30/00/02 と同じく全線の OR）。設計: docs/FM11AD2P_z80bd_async_design_v0.1.md）
// fm11_main_top_v0.32  版: 0.32（v0.31 から: Matenro 方式 Z80 ボード fm11_z80bd v0.1 を $FDB0-$FDBF に接続。ボード内 64KB は SDRAM 0x200000（sdram_ports v0.5 の z_*）。割り込みはメイン IRQ に OR。設計: docs/FM11AD2P_z80bd_s2_design_v0.1.md）  作成: 2026-12-12
// fm11_main_top_v0.31  版: 0.31（v0.30 から: sub v0.13。dbg_hw の下位 16 ビット（状態行 s:）を sub の二重読み不一致回数 vr_mis に変更）
// fm11_main_top_v0.30.v  版: 0.30（v0.29 から: sub バス追跡。sub v0.12 / kbd v0.6。出力 tr_req、入力 tr_a、出力 tr_q / tr_wp を外へ通す。ほかは v0.29 と同じ）
// fm11_main_top_v0.29.v  版: 0.29（v0.28 から: BSRAM の同番地同時読み書きをなくす。lram・secb・bootrom・shram の同期読み出しは、同じクロックで同じ番地へ書くときだけ止める（出力レジスタは前の値を保つ）。
//   mmr は分散 RAM に固定（syn_ramstyle）。v0.28 では合成が mem_addr のレジスタを BSRAM に取り込み、毎クロック読みながら書くので衝突していた。
//   根拠: Gowin UG285-1.3.7E §3.3 注[1]「同じ番地への読み出しと書き込みを同時に行ってはならない」。合成の rw_check（SUG550 表 5-36）は読み出し値を補うだけで、書き込みは保証しない。docs/FM11AD2P_sdram_timing_verify_v0.2.md §6）
// v0.28: 外部リセット（rst_n: 電源投入・S1・ソフトリセット）解除後にも crst による再リセットを行い、ce を与えて mc6809u にリセットを取り込ませる（F-BASIC 実行後のリセットでローダが暴走する不具合の修正）。ほかは v0.27 と同じ。
// v0.27: キーボード信号（k_ec/k_ed 等）の宣言を使用箇所より前に移動（暗黙宣言の警告 EX3638 の解消）。ほかは v0.26 と同じ。
// v0.26: 割り込み調査用 dbg_int[47:0] = {$FD03, $FD02, IRQ 立ち上がり回数, FIRQ 立ち上がり回数, IRQ ベクタ読み回数, FIRQ ベクタ読み回数}。ほかは v0.25 と同じ。
// v0.25: 行バッファ ダンプ。video v0.3（gd_a/gd_q）、kbd v0.5（0xFC → gb_req）。出力 gb_req / gb_a 入力 / gb_d 出力。ほかは v0.24 と同じ。
// v0.24: 画面ダンプ。kbd v0.4（受信 0xFD → scr_req）、sub v0.9（キャラクタ VRAM コードの第 3 読み出しポート）。出力 scr_req/scr_cols/scr_rows/scr_start/scr_d、入力 scr_a。ほかは v0.23 と同じ。
// v0.23: 動作 LED 用に act[1:0] = {HDD アクセス, FDC アクセス}（レジスタ アクセスまたは DMA 転送）を出力。ほかは v0.22 と同じ。
// v0.22: dbg_hw を FDC コマンド時点の DMAC ch1 スナップショット（カウント・ctl）、コマンド後の dack 回数・CPU の $FD33 読み出し回数・現在の ch1 ctl/カウントに変更（間欠ハング調査）。
// v0.21: ハング調査用に dbg_hw[71:0] = {FDC 24, DMAC 32, ストレージ 16 ビット} を追加。ほかは v0.20 と同じ。
// v0.20: dbg_key[31:0]（最後にサブへ渡したキーコード、渡した回数、受信バイト数）を追加。kbd v0.3 を使用。
// v0.19: デバッグ出力 dbg_fdc[47:0]（FDC の最後のコマンド/トラック/セクタ/$34/最後に読んだステータス/コマンド回数）を追加。機能は v0.18 と同じ。
// v0.18: fm11_sub v0.8 / fm11_kbd v0.2。サブの最初の $AFE0 書き込みでキーコード 0x0050 を投入（SUB-SYSTEM Error #7 の修正）。ほかは v0.17 と同じ。
// v0.34: ローダ ROM を loader_v0.3.hex（FAT セクタ・キャッシュ。HD0.IMG のエクステント表作成が約 50 秒かかっていたのを短縮）に変更。ほかは v0.33 と同じ。
// v0.17: ローダ ROM を loader_v0.2.hex（AD2+ 用 CRC）に変更。ほかは v0.16 と同じ。
// v0.16: DIP（$FD23）と ModeSW（mode400）を FM11.CFG（ldr_regs の CFG レジスタ +0 DIP、+1 MODE）から取る（LOADER_EN=1 のとき。LOADER_EN=0 では dip 端子、mode400 = 0）。
// v0.15: キーボード（USB シリアル受信 → fm11_kbd。サブ $AFE4/$AFEC/$AFED、メイン $FD00/$FD01/$FD03 bit6/$FD04 bit1）、RS232C ch0（i8251、$FD06/$FD07、$FD03 bit7）、ch1-4 スタブ（$FD24-$FD2B 読み 0）、漢字 ROM（fm11_sub v0.7）。端子: kbd_rx, rs_rxd, rs_txd。kbd_irq 端子は廃止。
// v0.14: ローダ・モード結合（パラメータ LOADER_EN = 1）。リセット後はメイン CPU がローダ ROM（BSRAM 4 KB、$F000）を走らせ、ローダ RAM $0000-$0FFF、セクタ・バッファ $1000-$11FF（窓 6）、画面窓 $2000-$27FF（サブのキャラクタ VRAM、白）、ストレージ窓 $E0xx を使う。ローダ完了（$E081 = 1）でメイン CPU 側とサブをリセットし FM-11 として起動。LOADER_EN = 0 なら従来どおり ld_* 端子から外部駆動（試験用）。
// v0.13: グラフィック（段階 3）。sdram_ports/ctrl v0.3（VRAM 用 g_* と映像 8 ワード・バースト v_*）、fm11_sub v0.5（VRAM 窓）、fm11_video v0.2（グラフィック + パレット合成）、パレット $FD98-$FD9F と表示許可 $FDA0 を追加。
// v0.12: 映像（fm11_video: キャラクタ表示 + DVI エンコード）を接続。サブ v0.4 のキャラクタ VRAM 表示側ポートと CRTC レジスタを使い、ANK ROM はローダ窓 4 で書く。pclk = ピクセル・クロック（25.2 MHz 相当。PLL は上位）。
// v0.11: 割り込み配線（$FD02 マスク、$FD03 要因 = PTM/DMA/EIRQ/キーボード、$FD2C のマスク、メイン CPU の IRQ = $FD03 != 0、FIRQ = main_firq）とブザー（beep | PTM O1 & $FD03 bit7）。
// v0.10: PTM（ptm6840、$FD38-$FD3F）を接続。ptm_irq_o は IRQ8 候補（$FD02 bit4 のマスクと IRQ 配線は別項）、ptm_o1 はブザー源（$FD03 bit7 とのゲートは別項）。
// v0.9: SDRAM コントローラ（sdram_ports + sdram_ctrl）を内蔵。メイン RAM・サブ ROM・ローダ書き込みを SDRAM に接続し、SDRAM ピンを出す。
// v0.8: サブ ROM を SDRAM 側へ（fm11_sub v0.3）。ローダ書き込み win_*_o と読み出し要求 rq_* を外へ出す。
// fm11_main_top_v0.6.v  版: 0.6  作成: 2026-12-06  ライセンス: MIT
// v0.6: サブシステム（fm11_sub: サブ CPU + サブ RAM/ROM + $AFxx I/O + 共有 RAM 128 B + $FD04/$FD05/$FD20-22）を接続。共有 RAM $FC80-$FCFF はサブと共有。メインの FIRQ（main_firq）は出力のみ（結線は別項）。
// v0.5: MDC（fm11_mdc、HD0）を接続。$FDC0-$FDC3/$FD2C のバス・サイクル生成と、DMAC ch2 へのグルー（読み出しは 1 バイト先読み、書き込みは dack_wr で busack を生成）。mdc_irq を出力。
// v0.4: システム・クロックを 54 MHz に変更（CE_PERIOD = 27 → E = 2.000 MHz、CLKS_PER_US = 54）。CPU 側の論理は v0.3 と同じ。
// v0.3: MMR（$FD80-$FD8F、セット = $FD90[3:0]、有効 = $FD93 bit7）と $7C00 窓（$FD93 bit6、$FD91/$FD92）を実装。ブート ROM の RAM 試験が MMR を使う（エミュレータ GetMemByte0/SetMemByte と同じ）。ブート ROM 有効中の $5xxx 書き込みは無視。
// v0.2: ブート ROM / 共有 RAM を BSRAM、I/O レジスタを分散 RAM に推論できる形へ（リセット・ループと非同期リセット内の配列アクセスを除去。v0.1 の合成は論理 14,734）
// メイン CPU 側の結合（ブート確認用の最小構成）: CPU + アドレス・デコード + ブート ROM + $FC00-$FFFF 共有 RAM + I/O レジスタ + FDC + DMAC + ストレージ部。
//  CPU は、ここでは自作コア mc6809u（ce 方式）を使う。メイン CPU を mc6809i（E/Q 駆動、第三者コード）にするかは未決（ソースがこの環境に無い）。
//  メモリ（物理 1 MB）は外部ポート mem_*（要求/応答）。SDRAM コントローラを接続する想定（試験ではモデル）。
//  未接続: サブ CPU・共有 RAM、MDC（ch2 のバス・グルー）、MMR（$FD80-$FD90 は単なる RAM）、PTM、映像、キーボード、RS232C。
//  メモリ・マップ（エミュレータ MainCpu.cpp の GetMemByte0 と同じ。MMR 無効時）:
//   $0000-$4FFF,$6000-$FBFF = RAM / $5000-$5FFF = ブート ROM（$FD93 bit0 = 0 の間）、そうでなければ RAM / $FC00-$FFFF = 共有 RAM（アドレス[11:0]）、$FD00-$FDFF = I/O
`timescale 1ns/1ps
module fm11_main_top #(parameter LOADER_EN = 1, parameter LOADER_FILE = "loader_v0.4.hex", parameter CE_PERIOD = 27, parameter FDC_FAST = 1, parameter CLKS_PER_US = 54, parameter SDRAM_INIT = 10800, parameter [15:0] KBD_DIV = 16'd468, parameter [15:0] RS_DIV = 16'd5624, parameter [8:0] KBD_BRK = 9'h100, parameter KBD_DEL_BS = 1,
    parameter UCODE_FILE = "ucode_v0.1.hex", parameter ENTRY_FILE = "entry_v0.1.hex", parameter ROUTES_FILE = "routes_v0.1.hex")(
    input  wire clk, input wire rst_n,
    input  wire [7:0] dip,                    // $FD23（BootDrv: ブート順/ドライブ。0 = 有効）
    // 外部メモリ（物理 1 MB）
    // SDRAM ピン（dq は分離。トップ階層で三状態にする）
    output wire sd_cke, sd_cs_n, sd_ras_n, sd_cas_n, sd_we_n, output wire [1:0] sd_ba, output wire [10:0] sd_a, output wire [3:0] sd_dqm,
    output wire [31:0] sd_dq_o, output wire sd_dq_oe, input wire [31:0] sd_dq_i, output wire sdram_ready, output wire w_overrun,
    // ローダ窓/SD（ストレージ部）
    input  wire ld_sel, input wire ld_we, input wire [7:0] ld_addr, input wire [7:0] ld_din, output wire [7:0] ld_dout,
    output wire sck, output wire mosi, input wire miso, output wire cs_n,
    output wire ldr_done, output wire [7:0] ldr_status, output wire mdc_irq, output wire ptm_irq_o, output wire ptm_o1, output wire buzzer, input wire kbd_rx, input wire rs_rxd, output wire rs_txd,
    input wire pclk, output wire [9:0] tmds_b, tmds_g, tmds_r, output wire vid_hs, vid_vs, vid_de, output wire vid_frame, output wire main_firq, output wire beep, output wire [15:0] sub_pc, output wire sub_unimpl,
    // サブ ROM（SDRAM 側）: ローダ書き込み（win_*）と、サブ CPU の読み出し要求（rq_*）。SDRAM アービタへ接続する
    // 観測
    output wire [15:0] cpu_pc, output wire cpu_unimpl, output wire [47:0] dbg_fdc, output wire [31:0] dbg_key, output wire [71:0] dbg_hw, output wire [1:0] act,
    output wire scr_req, output wire [7:0] scr_cols, output wire [7:0] scr_rows, output wire [10:0] scr_start, input wire [10:0] scr_a, output wire [7:0] scr_d,
    output wire gb_req, input wire [7:0] gb_a, output wire [23:0] gb_d, output wire [47:0] dbg_int,
    output wire tr_req, input wire [6:0] tr_a, output wire [31:0] tr_q, output wire [6:0] tr_wp);

    // ---------------- ローダ・モードとコア・リセット ----------------
    wire ldr_done_w; wire lm = (LOADER_EN != 0) && !ldr_done_w;
    reg done_q; reg [8:0] crst; reg ce_r; reg [5:0] rcc;
    wire rstc_n = rst_n & (crst == 9'd0);
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin done_q <= 0; crst <= 9'd300; ce_r <= 0; rcc <= 0; end   // v0.28: 外部リセット解除後も再リセット（ce を与えて CPU にリセットを取り込ませる）
        else begin done_q <= ldr_done_w; if (LOADER_EN != 0 && ldr_done_w && !done_q) crst <= 9'd300; else if (crst != 0) crst <= crst - 9'd1;
            // 再リセット中は、リセットを受け付けさせるため CPU に ce を間隔を空けて与える（サブと同じ。mc6809u は ce でリセットを取り込む）
            ce_r <= 0; if (crst == 0) rcc <= 0; else if (!busy && !ce_r && rcc >= 6'd26) begin ce_r <= 1; rcc <= 0; end else if (rcc != 6'd63) rcc <= rcc + 6'd1; end
    end
    reg l_s, l_w, l_r; reg [7:0] l_a, l_d; wire [7:0] l_q; reg lw_we; reg [10:0] lw_a; reg [7:0] lw_d; reg lram_we; reg [11:0] lram_wa; reg [7:0] lram_wd;
    reg [7:0] lram [0:4095]; reg [7:0] secb [0:511]; reg [7:0] lrom [0:4095]; reg [7:0] lram_q, secb_q, lrom_q;
    initial $readmemh(LOADER_FILE, lrom);
    assign ldr_done = ldr_done_w;
    // ---------------- サブシステム ----------------
    // 前方参照を避けるため、ここで宣言する（v0.13: 暗黙宣言の警告対策）
    reg cpu_we_io, cpu_re_io; reg [7:0] io_a; reg [7:0] io_d; reg io_rw;
    // ---- Matenro 方式 Z80 ボード（$FDB0-$FDBF）。ボード内 64KB は SDRAM 0x200000（v0.32）。zclk = clk、割り込みは *IRQ9（v0.33）
    wire z_sel = (io_a[7:4] == 4'hB); wire [7:0] z_q; wire z_irq;
    wire z_mreq, z_mwe, z_mack; wire [15:0] z_ma; wire [7:0] z_mwd, z_mrd; wire z_con_we, z_halt; wire [7:0] z_con_d; wire [15:0] z_pc;
    fm11_z80bd #(.CLKDIV(7)) z80bd(.clk(clk), .rst_n(rstc_n), .zclk(clk), .m_a(io_a[3:0]), .m_we(cpu_we_io & z_sel), .m_re(cpu_re_io & z_sel), .m_wd(io_d), .m_rd(z_q), .irq_o(z_irq),
        .mem_req(z_mreq), .mem_we(z_mwe), .mem_a(z_ma), .mem_wd(z_mwd), .mem_ack(z_mack), .mem_rd(z_mrd), .con_we(z_con_we), .con_d(z_con_d), .z_halt(z_halt), .z_pc(z_pc));
    // マザーバスの *IRQ0-*IRQ9（負論理）。本体の装置は $FD03 を通して IRQ に入るので、ここでは拡張ボードだけを置く
    wire [9:0] mb_irq_n = {~z_irq, 9'h1FF};
    reg ce; reg [7:0] cpu_din; wire [15:0] addr; wire [7:0] dout; wire rw, vma, lic, bs, ba, busy, unimpl;
    wire [7:0] sub_q; wire sub_msel; wire [7:0] shb_rd; reg shr_we;
    wire [2:0] win_sel; wire win_we; wire [17:0] win_addr; wire [7:0] win_data;
    reg mem_req, mem_we; reg [19:0] mem_addr; reg [7:0] mem_wdata; wire mem_ack; wire [7:0] mem_rdata;
    wire [71:0] cfg_flat; wire [7:0] fd0_type, fd1_type, hd_type;
    wire [7:0] dip_eff = (LOADER_EN != 0) ? cfg_flat[7:0] : dip; wire mode400_eff = (LOADER_EN != 0) ? cfg_flat[8] : 1'b0;
    wire fdc_fast_eff = (LOADER_EN != 0) ? cfg_flat[24] : (FDC_FAST != 0);   // v0.35: FM11.CFG の FDC_FAST（cfg[3] bit0）
    wire [15:0] vr_mis; wire rq_req; wire [18:0] rq_a; wire rq_ack; wire [7:0] rq_d;
    wire c_req, c_we, c_ack; wire [22:0] c_addr; wire [7:0] c_wdata, c_rdata;
    wire c_burst, c_rvalid, c_w32; wire [3:0] c_be; wire [31:0] c_wdata32, c_rdata32;
    wire g_req, g_we, g_ack; wire [15:0] g_wa; wire [2:0] g_be; wire [23:0] g_wd, g_rd;
    wire v_req, v_ack, v_valid; wire [15:0] v_wa; wire [23:0] v_rd; wire [14:0] gvd_ad; wire [7:0] gopt;
    reg [3:0] pal [0:7]; reg [7:0] r_a0; integer pi;
    sdram_ports sdp(.clk(clk), .rst_n(rst_n), .m_req(mem_req), .m_we(mem_we), .m_addr(mem_addr), .m_wdata(mem_wdata), .m_ack(mem_ack), .m_rdata(mem_rdata),
        .rq_req(rq_req), .rq_a(rq_a), .rq_ack(rq_ack), .rq_d(rq_d),
        .z_req(z_mreq), .z_we(z_mwe), .z_a(z_ma), .z_wd(z_mwd), .z_ack(z_mack), .z_rd(z_mrd),
        .g_req(g_req), .g_we(g_we), .g_wa(g_wa), .g_be(g_be), .g_wd(g_wd), .g_ack(g_ack), .g_rd(g_rd), .v_req(v_req), .v_wa(v_wa), .v_ack(v_ack), .v_valid(v_valid), .v_rd(v_rd), .c_rvalid(c_rvalid), .c_burst(c_burst),
        .c_w32(c_w32), .c_be(c_be), .c_wdata32(c_wdata32), .c_rdata32(c_rdata32), .w_we(win_we), .w_sel(win_sel), .w_addr(win_addr), .w_data(win_data), .w_overrun(w_overrun),
        .c_req(c_req), .c_we(c_we), .c_addr(c_addr), .c_wdata(c_wdata), .c_ack(c_ack), .c_rdata(c_rdata), .c_ready(sdram_ready));
    sdram_ctrl #(.INIT_CLKS(SDRAM_INIT)) sdc(.clk(clk), .rst_n(rst_n), .req(c_req), .we(c_we), .addr(c_addr), .wdata(c_wdata), .burst(c_burst), .rvalid(c_rvalid), .w32(c_w32), .be(c_be), .wdata32(c_wdata32), .rdata32(c_rdata32), .ack(c_ack), .rdata(c_rdata), .ready(sdram_ready),
        .sd_cke(sd_cke), .sd_cs_n(sd_cs_n), .sd_ras_n(sd_ras_n), .sd_cas_n(sd_cas_n), .sd_we_n(sd_we_n), .sd_ba(sd_ba), .sd_a(sd_a), .sd_dqm(sd_dqm), .sd_dq_o(sd_dq_o), .sd_dq_oe(sd_dq_oe), .sd_dq_i(sd_dq_i));
    wire [10:0] cv_a; wire [7:0] cv_code, cv_attr; wire [7:0] c_r1, c_r6, c_r10, c_r11, c_r12, c_r13, c_r14, c_r15; wire c_e0b5;
    fm11_video video(.gd_a(gb_a), .gd_q(gb_d), .clk(clk), .pclk(pclk), .rst_n(rst_n), .ank_we(win_we && win_sel == 3'd4), .ank_wa(win_addr[11:0]), .ank_wd(win_data), .gvd_ad(gvd_ad), .gopt(gopt), .pal({pal[7], pal[6], pal[5], pal[4], pal[3], pal[2], pal[1], pal[0]}), .a0(lm ? 8'h03 : r_a0), .v_req(v_req), .v_wa(v_wa), .v_ack(v_ack), .v_valid(v_valid), .v_rd(v_rd),
        .c_r1(c_r1), .c_r6(c_r6), .c_r10(c_r10), .c_r11(c_r11), .c_r12(c_r12), .c_r13(c_r13), .c_r14(c_r14), .c_r15(c_r15), .c_e0b5(c_e0b5),
        .cv_a(cv_a), .cv_code(cv_code), .cv_attr(cv_attr), .tmds_b(tmds_b), .tmds_g(tmds_g), .tmds_r(tmds_r), .vid_hs(vid_hs), .vid_vs(vid_vs), .vid_de(vid_de), .frame_start(vid_frame));
    // キーボード関連の信号（サブとの接続より前に宣言する。暗黙の 1 ビット宣言を避ける）
    wire k_inj, k_rxv; wire k_v, k_e4set, k_brk, sub_ed_rd, sub_e4b0, kbd_irq; wire [7:0] k_ec, k_ed, kd00, kd01;
    fm11_sub #(.SUB_CE(27), .NMI_CLKS(1080000)) sub(.vr_mis(vr_mis), .tr_frz(tr_req), .tr_a(tr_a), .tr_q(tr_q), .tr_wp(tr_wp), .clk(clk), .rst_n(rstc_n & ~lm), .lw_we(lw_we), .lw_a(lw_a), .lw_d(lw_d), .rq_req(rq_req), .rq_a(rq_a), .rq_ack(rq_ack), .rq_d(rq_d),
        .g_req(g_req), .g_we(g_we), .g_wa(g_wa), .g_be(g_be), .g_wd(g_wd), .g_ack(g_ack), .g_rd(g_rd), .gvd_ad(gvd_ad), .gopt(gopt),
        .m_we(cpu_we_io), .m_re(cpu_re_io), .m_a(io_a), .m_d(io_d), .m_q(sub_q), .m_sel(sub_msel), .main_firq(main_firq),
        .k_v(k_v), .k_ec(k_ec), .k_ed(k_ed), .k_e4set(k_e4set), .brk_set(k_brk), .ed_rd(sub_ed_rd), .e4b0(sub_e4b0),
        .sh_a(addr[6:0]), .sh_we(shr_we), .sh_wd(dout), .sh_rd(shb_rd), .mode400(mode400_eff), .beep(beep), .sub_pc(sub_pc), .sub_unimpl(sub_unimpl), .kbd_inj(k_inj),
        .dv_a(scr_a), .dv_q(scr_d), .vclk(pclk), .cv_a(cv_a), .cv_code(cv_code), .cv_attr(cv_attr), .crtc_r1(c_r1), .crtc_r6(c_r6), .crtc_r10(c_r10), .crtc_r11(c_r11), .crtc_r12(c_r12), .crtc_r13(c_r13), .crtc_r14(c_r14), .crtc_r15(c_r15), .e0b5(c_e0b5));
    // ---------------- MDC（HD0）----------------
    wire m_sd_req, m_sd_wr, m_sd_done, m_sd_err, m_bb_we, m_media_ok; wire [31:0] m_sd_lba, m_img_sectors; wire [7:0] m_bb_addr, m_bb_din, m_bb_dout;
    // ---------------- ストレージ ----------------

    wire b_req, b_wr, b_done, b_err; wire [1:0] b_file; wire [31:0] b_off; wire [10:0] b_len; wire [9:0] b_buf_addr; wire [7:0] b_buf_wdata, b_buf_rdata; wire b_buf_we;
    wire sd_ready; wire [15:0] dbg_stor; wire [23:0] dbg_fdc24; wire [31:0] dbg_dmac; assign dbg_hw = {snap_cnt, snap_ctl, n_dack, n_cpu33, dbg_dmac[31:24], vr_mis[15:0]}; // s: = 二重読み不一致回数（旧: DMAC）
    fm11_storage #(.DIV_INIT(8), .DIV_FAST(2)) st(.clk(clk), .rst_n(rst_n), .ld_sel(LOADER_EN ? l_s : ld_sel), .ld_we(LOADER_EN ? l_w : ld_we), .ld_re(1'b0), .ld_addr(LOADER_EN ? l_a : ld_addr), .ld_din(LOADER_EN ? l_d : ld_din), .ld_dout(ld_dout),
        .win_sel(win_sel), .win_we(win_we), .win_addr(win_addr), .win_data(win_data), .cfg_flat(cfg_flat),
        .fd0_type(fd0_type), .fd1_type(fd1_type), .hd_type(hd_type), .status(ldr_status), .done(ldr_done_w),
        .sck(sck), .mosi(mosi), .miso(miso), .cs_n(cs_n),
        .a_sd_req(m_sd_req), .a_sd_wr(m_sd_wr), .a_sd_lba(m_sd_lba), .a_sd_done(m_sd_done), .a_sd_err(m_sd_err), .a_bb_addr(m_bb_addr), .a_bb_din(m_bb_din), .a_bb_we(m_bb_we), .a_bb_dout(m_bb_dout), .a_media_ok(m_media_ok), .a_img_sectors(m_img_sectors),
        .b_req(b_req), .b_file(b_file), .b_off(b_off), .b_len(b_len), .b_wr(b_wr), .b_done(b_done), .b_err(b_err),
        .b_buf_addr(b_buf_addr), .b_buf_wdata(b_buf_wdata), .b_buf_we(b_buf_we), .b_buf_rdata(b_buf_rdata), .sd_ready(sd_ready), .dbg(dbg_stor));

    // ---------------- ブート ROM（ローダ窓 0 から書かれる。試験では階層参照で初期化してよい）----------------
    reg [7:0] bootrom [0:4095];
    always @(posedge clk) if (win_we && win_sel == 3'd0) bootrom[win_addr[11:0]] <= win_data;
    integer q;
    reg [7:0] mmr [0:255] /* synthesis syn_ramstyle = "distributed_ram" */; initial for (q = 0; q < 256; q = q + 1) mmr[q] = 8'h00;
    reg mmr_we; reg [7:0] mmr_wa, mmr_wd;
    reg [7:0] rom_q, sh_q; reg [2:0] rc; reg pw;
    reg sh_we; reg [11:0] sh_wa; reg [7:0] sh_wd; reg io_we; reg [7:0] io_wa, io_wd;
    wire [11:0] rom_ra = (bs_st == 3'd0) ? {11'h7FF, rc[2]} | 12'hFFE : addr[11:0];

    // ---------------- FDC / DMAC ----------------
    wire [7:0] fdc_dout, dma_dout_reg, fdc_dma_dout, dev_wdata; wire fdc_drq, fdc_irq, fdc_irq6;
    wire [3:0] dack_rd, dack_wr; wire halt_req, irq2, dbusy;
    wire m_req, m_we; wire [19:0] m_addr; wire [7:0] m_wdata; reg m_ack; reg [7:0] m_rdata;
    // ---- MDC バス・サイクルと DMAC ch2 グルー ----
    wire [7:0] mdc_db_out; wire mdc_db_drive, mdc_db_en, mdc_fd2c_low, mdc_busreq;
    reg [3:0] eb_cnt; reg [4:0] ak; reg [3:0] settle; reg pf_valid; reg [7:0] pf_byte; reg hd_wr;
    wire ack_act = (ak != 0);
    wire mdc_cyc = cpu_we_io | cpu_re_io | (eb_cnt != 0);
    wire dack2 = dack_rd[2] | dack_wr[2];
    wire dreq2 = hd_wr ? (mdc_busreq && !ack_act && settle == 0 && !dack_wr[2]) : pf_valid;
    fm11_mdc mdc(.clk(clk), .rst_n(rstc_n), .ab(io_a), .page_fd(mdc_cyc), .sel_mdc_in(1'b0), .sel_2c_in(1'b0), .eb(mdc_cyc), .rwb(io_rw), .ioihb_n(!ack_act),
        .busack_n(!ack_act), .db_in(ack_act ? dev_wdata : io_d), .db_out(mdc_db_out), .db_drive(mdc_db_drive), .db_en(mdc_db_en),
        .fd2c_bit2_low(mdc_fd2c_low), .irq_oc(mdc_irq), .busreq_oc(mdc_busreq),
        .sd_req(m_sd_req), .sd_wr(m_sd_wr), .sd_lba(m_sd_lba), .sd_done(m_sd_done), .sd_err(m_sd_err),
        .bb_addr(m_bb_addr), .bb_din(m_bb_din), .bb_we(m_bb_we), .bb_dout(m_bb_dout), .media_ok(m_media_ok), .wp(1'b0), .img_sectors(m_img_sectors));
    always @(posedge clk or negedge rstc_n) begin
        if (!rstc_n) begin eb_cnt <= 0; ak <= 0; settle <= 0; pf_valid <= 0; pf_byte <= 0; hd_wr <= 0; end
        else begin
            if (cpu_we_io | cpu_re_io) eb_cnt <= 4'd8; else if (eb_cnt != 0) eb_cnt <= eb_cnt - 4'd1;
            if (cpu_we_io && io_a == 8'hC0) hd_wr <= (io_d == 8'h23);
            if (dack_rd[2]) pf_valid <= 0;
            if (ak != 0) begin
                ak <= ak - 5'd1;
                if (ak == 5'd5 && !hd_wr) pf_byte <= mdc_db_out;      // 読み出し: busack 中だけ mdc がバスを駆動する
                if (ak == 5'd1) settle <= 4'd8;                       // mdc が ack_end を処理して次バイトへ進むまで待つ
            end else if (settle != 0) begin
                settle <= settle - 4'd1;
                if (settle == 4'd1 && !hd_wr) pf_valid <= 1;
            end else begin
                if (!hd_wr && mdc_busreq && !pf_valid) ak <= 5'd10;
                if (hd_wr && dack_wr[2]) ak <= 5'd10;
            end
        end
    end
    wire fdc_sel = (io_a[7:3] == 5'b00110);
    wire ptm_sel = (io_a[7:3] == 5'b00111);   // $FD38-$FD3F
    wire [7:0] ptm_q; wire ptm_irq; wire [2:0] ptm_o;
    ptm6840 #(.SYSCLK_HZ(CLKS_PER_US * 1000000), .CLK_C_HZ(19200)) ptm(.clk(clk), .rst_n(rstc_n), .e_tick(ce), .we(ptm_sel & cpu_we_io), .re(ptm_sel & cpu_re_io), .rs(io_a[2:0]), .din(io_d), .dout(ptm_q), .irq(ptm_irq), .o(ptm_o));
    assign ptm_irq_o = ptm_irq; assign ptm_o1 = ptm_o[0];
    // ---- 割り込み: $FD02 マスク、$FD03 要因（エミュレータ MainCpu.cpp Fm11IRQ/Fm11EIRQ 準拠）、$FD2C EIRQ、$FD03 bit7 書き込み = ブザー許可 ----
    reg [7:0] r02, r2c; reg beep_en;
    always @(posedge clk) begin
        if (!rstc_n) begin r02 <= 0; r2c <= 0; beep_en <= 0; end
        else if (cpu_we_io) begin
            if (io_a == 8'h02) r02 <= io_d;
            if (io_a == 8'h2C) r2c <= io_d;
            if (io_a == 8'h03) beep_en <= io_d[7];
        end
    end
    always @(posedge clk) begin
        if (!rstc_n) begin r_a0 <= 0; for (pi = 0; pi < 8; pi = pi + 1) pal[pi] <= 4'd0; end
        else if (cpu_we_io) begin
            if (io_a[7:3] == 5'b10011) pal[io_a[2:0]] <= io_d[3:0];   // $FD98-$FD9F
            if (io_a == 8'hA0) r_a0 <= io_d;
        end
    end
    wire [7:0] eirq = {1'b0, fdc_irq6 & r2c[3], 3'd0, ~mdc_fd2c_low, 2'd0};      // RS232C/LPT は未実装（0）
    // ---- キーボード（fm11_kbd）と RS232C ch0（i8251）----
    fm11_kbd #(.DEL_AS_BS(KBD_DEL_BS), .BRK_BYTE(KBD_BRK), .TICK_CLKS(CLKS_PER_US * 16667)) kbd(.clk(clk), .rst_n(rstc_n), .rx(kbd_rx), .div(KBD_DIV), .main_mode(r02[7]), .e4b0(sub_e4b0),
        .ed_rd(sub_ed_rd), .fd01_rd(cpu_re_io & (io_a == 8'h01)), .k_v(k_v), .k_ec(k_ec), .k_ed(k_ed), .k_e4set(k_e4set), .d00(kd00), .d01(kd01), .kbd_irq(kbd_irq), .brk_set(k_brk), .inj(k_inj), .rx_v(k_rxv), .scr_req(scr_req), .gb_req(gb_req), .tr_req(tr_req));
    wire rs_sel = (io_a[7:1] == 7'b0000011); wire [7:0] rs_q; wire rs_irq_rx, rs_irq_tx;
    i8251 rs(.clk(clk), .rst_n(rstc_n), .div(RS_DIV), .cs(rs_sel & (cpu_we_io | cpu_re_io)), .a0(io_a[0]), .we(cpu_we_io), .re(cpu_re_io), .din(io_d), .dout(rs_q), .rxd(rs_rxd), .txd(rs_txd), .irq_rx(rs_irq_rx), .irq_tx(rs_irq_tx));
    wire [7:0] fd03 = {(r02[2] & rs_irq_rx) | (r02[1] & rs_irq_tx), kbd_irq & r02[7], ((fdc_irq6 & r2c[3]) | mdc_irq), irq2, 3'd0, ptm_irq & r02[4]};   // ミニ FDC、PRN は未実装（0）
    assign buzzer = beep | (ptm_o[0] & beep_en);
    wire dmac_sel = (io_a >= 8'h40 && io_a <= 8'h57) || (io_a >= 8'h94 && io_a <= 8'h97);
    fdc_mb8877 #(.CLKS_PER_US(CLKS_PER_US)) fdc(.clk(clk), .rst_n(rstc_n), .FAST(fdc_fast_eff), .cs(fdc_sel & (cpu_we_io | cpu_re_io)), .we(cpu_we_io), .re(cpu_re_io), .addr(io_a[2:0]), .din(io_d),
        .dout(fdc_dout), .dma_rd(dack_rd[1]), .dma_wr(dack_wr[1]), .dma_wdata(dev_wdata), .dma_dout(fdc_dma_dout), .drq(fdc_drq), .irq(fdc_irq), .irq_fd2c6(fdc_irq6),
        .drv_ok_fd({fd1_type == 8'd1, fd0_type == 8'd1}),
        .b_req(b_req), .b_file(b_file), .b_off(b_off), .b_len(b_len), .b_wr(b_wr), .b_done(b_done), .b_err(b_err),
        .b_buf_addr(b_buf_addr), .b_buf_wdata(b_buf_wdata), .b_buf_we(b_buf_we), .b_buf_rdata(b_buf_rdata), .dbg(dbg_fdc24));
    // ---- デバッグ: FDC アクセスの最後の値 ----
    reg [7:0] dbg_cmd, dbg_trk, dbg_sec, dbg_h34, dbg_st, dbg_n; reg dbg_rd0;
    always @(posedge clk or negedge rstc_n) begin
        if (!rstc_n) begin dbg_cmd <= 0; dbg_trk <= 0; dbg_sec <= 0; dbg_h34 <= 0; dbg_st <= 0; dbg_n <= 0; dbg_rd0 <= 0; end
        else begin
            dbg_rd0 <= fdc_sel & cpu_re_io & (io_a[2:0] == 3'd0);
            if (dbg_rd0) dbg_st <= fdc_dout;
            if (fdc_sel & cpu_we_io) case (io_a[2:0])
                3'd0: begin dbg_cmd <= io_d; dbg_n <= dbg_n + 8'd1; end
                3'd1: dbg_trk <= io_d; 3'd2: dbg_sec <= io_d; 3'd4: dbg_h34 <= io_d; default: ; endcase
        end
    end
    reg [15:0] snap_cnt, n_dack; reg [7:0] snap_ctl, n_cpu33;
    always @(posedge clk or negedge rstc_n) begin
        if (!rstc_n) begin snap_cnt <= 0; snap_ctl <= 0; n_dack <= 0; n_cpu33 <= 0; end
        else begin
            if (fdc_sel & cpu_we_io & (io_a[2:0] == 3'd0)) begin snap_cnt <= dbg_dmac[23:8]; snap_ctl <= dbg_dmac[31:24]; n_dack <= 0; n_cpu33 <= 0; end
            else begin
                if (dack_rd[1] | dack_wr[1]) n_dack <= n_dack + 16'd1;
                if (fdc_sel & cpu_re_io & (io_a[2:0] == 3'd3)) n_cpu33 <= n_cpu33 + 8'd1;
            end
        end
    end
    reg [15:0] dbg_kc; reg [7:0] dbg_kq, dbg_kb;
    always @(posedge clk) begin
        if (!rstc_n) begin dbg_kc <= 0; dbg_kq <= 0; dbg_kb <= 0; end
        else begin
            if (k_v) begin dbg_kc <= {k_ec, k_ed}; dbg_kq <= dbg_kq + 8'd1; end
            if (k_rxv) dbg_kb <= dbg_kb + 8'd1;   // 受信ラインの立ち下がり（スタートビット + データ中のエッジも数えるので「受信が来た」目安）
        end
    end
    assign dbg_key = {dbg_kc, dbg_kq, dbg_kb};
    assign dbg_fdc = {dbg_cmd, dbg_trk, dbg_sec, dbg_h34, dbg_st, dbg_n};
    reg halt_ack;
    dmac #(.HOLD_CLKS(CE_PERIOD * 4)) dm(.clk(clk), .rst_n(rstc_n), .cs(dmac_sel & (cpu_we_io | cpu_re_io)), .we(cpu_we_io), .re(cpu_re_io), .addr(io_a), .din(io_d), .dout(dma_dout_reg),
        .dreq({1'b0, dreq2, fdc_drq, 1'b0}), .dack_rd(dack_rd), .dack_wr(dack_wr), .dev_rdata({8'd0, pf_byte, fdc_dma_dout, 8'd0}), .dev_wdata(dev_wdata),
        .halt_req(halt_req), .halt_ack(halt_ack), .m_req(m_req), .m_we(m_we), .m_addr(m_addr), .m_wdata(m_wdata), .m_ack(m_ack), .m_rdata(m_rdata), .irq2(irq2), .busy(dbusy), .dbg(dbg_dmac));

    // ---------------- CPU ----------------
    wire [15:0] o_x, o_y, o_u, o_s, o_upc; wire [7:0] o_a, o_b, o_dp, o_cc;
    mc6809u #(.UCODE_FILE(UCODE_FILE), .ENTRY_FILE(ENTRY_FILE), .ROUTES_FILE(ROUTES_FILE)) cpu(.clk(clk), .ce(ce | ce_r), .din(cpu_din),
        .irq_n(~(|fd03) & (&mb_irq_n)), .firq_n(~main_firq), .nmi_n(1'b1), .halt_n(~halt_req), .reset_n(rstc_n), .addr(addr), .dout(dout), .rw(rw), .vma(vma), .lic(lic), .bs(bs), .ba(ba), .busy(busy), .unimpl(unimpl),
        .o_upc(o_upc), .o_pc(cpu_pc), .o_x(o_x), .o_y(o_y), .o_u(o_u), .o_s(o_s), .o_a(o_a), .o_b(o_b), .o_dp(o_dp), .o_cc(o_cc));
    assign cpu_unimpl = unimpl;
    always @(posedge clk) halt_ack <= ba & bs;

    // ---------------- 共有 RAM（$FC00-$FFFF → [11:0]）と I/O レジスタ ----------------
    reg [7:0] shram [0:4095]; reg [7:0] ioreg [0:255]; reg [7:0] r93;
    initial for (q = 0; q < 256; q = q + 1) ioreg[q] = 8'h00;
    always @(posedge clk) begin
        // 同期読み出しは、同じクロックで同じ番地へ書くときは行わない（UG285 §3.3 注[1]）
        if (!(lram_we && lram_wa == addr[11:0])) lram_q <= lram[addr[11:0]];
        if (!(win_we && win_sel == 3'd6 && win_addr[8:0] == addr[8:0])) secb_q <= secb[addr[8:0]];
        lrom_q <= lrom[addr[11:0]];
        if (lram_we) lram[lram_wa] <= lram_wd;
        if (win_we && win_sel == 3'd6) secb[win_addr[8:0]] <= win_data;
        if (!(win_we && win_sel == 3'd0 && win_addr[11:0] == rom_ra)) rom_q <= bootrom[rom_ra];
        if (!(sh_we && sh_wa == addr[11:0])) sh_q <= shram[addr[11:0]];
        if (sh_we) shram[sh_wa] <= sh_wd;
        if (io_we) ioreg[io_wa] <= io_wd;
        if (mmr_we) mmr[mmr_wa] <= mmr_wd;
    end
    wire [7:0] io_rd = z_sel ? z_q : (io_a == 8'h23) ? dip_eff : (io_a == 8'h00) ? kd00 : (io_a == 8'h01) ? kd01 : rs_sel ? rs_q : (io_a >= 8'h24 && io_a <= 8'h2B) ? 8'h00 : sub_msel ? sub_q : ptm_sel ? ptm_q : (io_a == 8'h37) ? fdc_dout : fdc_sel ? fdc_dout : dmac_sel ? dma_dout_reg
                     : (io_a == 8'h2C) ? eirq : (io_a == 8'h03) ? fd03 : (io_a[7:2] == 6'b110000) ? (mdc_db_drive ? mdc_db_out : 8'hFF) : (io_a == 8'h93) ? r93 : (io_a[7:4] == 4'h8) ? mmr[{ioreg[8'h90][3:0], io_a[3:0]}] : ioreg[io_a];
    // ---------------- バス・サイクル FSM ----------------
    localparam B_RST = 0, B_PRES = 1, B_MEM = 2, B_CE = 3, B_WAIT0 = 4, B_WAIT1 = 5;
    reg [2:0] bs_st; reg [3:0] rcnt; reg [15:0] a_l; reg [7:0] d_l; reg rw_l; reg [5:0] cyc;   // v0.36: gap → cyc（ce からの経過クロック）
    wire is_shr = (addr[15:7] == 9'h1F9);
    wire is_io = (addr[15:8] == 8'hFD); wire is_sh = (addr[15:10] == 6'b111111) && !is_io;
    wire is_win = r93[6] && (addr[15:10] == 6'b011111);
    wire [15:0] win_a = {ioreg[8'h92], 8'h00} + addr;
    wire [19:0] phys = is_win ? {ioreg[8'h91][3:0], win_a} : r93[7] ? {mmr[{ioreg[8'h90][3:0], addr[15:12]}], addr[11:0]} : {4'd0, addr};
    wire is_rom = (addr[15:12] == 4'h5) && !r93[0];
    wire to_sdram = vma && !lm && !is_io && !is_sh && !is_rom;   // v0.37: SDRAM 行きのアクセス（B_PRES の最後の else と同じ条件）
    always @(posedge clk or negedge rstc_n) begin
        if (!rstc_n) begin
            bs_st <= B_RST; ce <= 0; cpu_din <= 8'hFF; mem_req <= 0; mem_we <= 0; mem_addr <= 0; mem_wdata <= 0; cpu_we_io <= 0; cpu_re_io <= 0; io_a <= 0; io_d <= 0; io_rw <= 1;
            r93 <= 8'h00; m_ack <= 0; m_rdata <= 0; cyc <= 0; rcnt <= 0;
            l_s <= 0; l_w <= 0; l_r <= 0; l_a <= 0; l_d <= 0; lw_we <= 0; lw_a <= 0; lw_d <= 0; lram_we <= 0; lram_wa <= 0; lram_wd <= 0;
            rc <= 0; pw <= 0; shr_we <= 0; mmr_we <= 0; mmr_wa <= 0; mmr_wd <= 0; sh_we <= 0; io_we <= 0; sh_wa <= 0; sh_wd <= 0; io_wa <= 0; io_wd <= 0;
        end else begin
            l_s <= 0; l_w <= 0; l_r <= 0; lw_we <= 0; lram_we <= 0;
            ce <= 0; cpu_we_io <= 0; cpu_re_io <= 0; m_ack <= 0; sh_we <= 0; io_we <= 0; mmr_we <= 0; shr_we <= 0;
            if (cyc != 6'd63) cyc <= cyc + 6'd1;   // v0.36: ce からの経過クロック（B_CE で ce を出すと 0）
            // DMAC のメモリ・アクセス（CPU は HALT 中）
            if (m_req && !m_ack && bs_st != B_MEM) begin
                if (!mem_req) begin mem_req <= 1; mem_we <= m_we; mem_addr <= m_addr; mem_wdata <= m_wdata; end
                else if (mem_ack) begin mem_req <= 0; m_ack <= 1; m_rdata <= mem_rdata; end
            end else case (bs_st)
            B_RST: begin
                // リセット直後: 共有 RAM のベクタを ROM の末尾から複写（エミュレータ SimRESET と同じ）
                rc <= rc + 3'd1;
                if (rc == 3'd2) begin sh_we <= 1; sh_wa <= 12'hFFE; sh_wd <= rom_q; end
                if (rc == 3'd6) begin sh_we <= 1; sh_wa <= 12'hFFF; sh_wd <= rom_q; end
                if (rc == 3'd7) bs_st <= B_PRES;
            end
            B_PRES: begin
                // CPU は address/dout/rw を出し終えている（busy=0）。この 1 サイクルを処理して ce を与える
                if (!busy && !pw && to_sdram) begin   // v0.37（案 A）: SDRAM 行きは pw を待たない（phys は分散 RAM の MMR からの組み合わせ）
                    mem_req <= 1; mem_we <= !rw; mem_addr <= phys; mem_wdata <= dout; bs_st <= B_MEM; rcnt <= 0;
                end
                else if (!busy && !pw) pw <= 1;
                else if (!busy) begin
                    pw <= 0;
                    if (!vma) begin cpu_din <= 8'hFF; bs_st <= B_CE; end
                    else if (lm) begin   // ローダ・モードのアドレス空間
                        if (addr[15:12] == 4'h0) begin if (rw) cpu_din <= lram_q; else begin lram_we <= 1; lram_wa <= addr[11:0]; lram_wd <= dout; end bs_st <= B_CE; end
                        else if (addr[15:12] == 4'h1) begin if (rw) cpu_din <= secb_q; bs_st <= B_CE; end
                        else if (addr[15:11] == 5'b00100) begin if (rw) cpu_din <= 8'h00; else begin lw_we <= 1; lw_a <= addr[10:0]; lw_d <= dout; end bs_st <= B_CE; end
                        else if (addr[15:8] == 8'hE0) begin l_s <= 1; l_w <= !rw; l_r <= rw; l_a <= addr[7:0]; l_d <= dout; bs_st <= B_MEM; rcnt <= 1; end
                        else if (addr[15:12] == 4'hF) begin if (rw) cpu_din <= lrom_q; bs_st <= B_CE; end
                        else begin if (rw) cpu_din <= 8'hFF; bs_st <= B_CE; end
                    end
                    else if (is_io) begin
                        io_a <= addr[7:0]; io_d <= dout; io_rw <= rw;
                        if (rw) begin cpu_re_io <= 1; bs_st <= B_MEM; rcnt <= 1; end
                        else begin cpu_we_io <= 1; bs_st <= B_MEM; rcnt <= 1;
                            if (addr[7:0] == 8'h93) r93 <= dout; else if (addr[7:4] == 4'h8) begin mmr_we <= 1; mmr_wa <= {ioreg[8'h90][3:0], addr[3:0]}; mmr_wd <= dout; end else if (!(addr[7:3] == 5'b00110) && !((addr[7:0] >= 8'h40 && addr[7:0] <= 8'h57) || (addr[7:0] >= 8'h94 && addr[7:0] <= 8'h97))) begin io_we <= 1; io_wa <= addr[7:0]; io_wd <= dout; end end
                    end else if (is_sh) begin
                        if (rw) cpu_din <= is_shr ? shb_rd : sh_q; else if (is_shr) shr_we <= 1; else begin sh_we <= 1; sh_wa <= addr[11:0]; sh_wd <= dout; end
                        bs_st <= B_CE;
                    end else if (is_rom && rw) begin cpu_din <= rom_q; bs_st <= B_CE; end
                    else if (is_rom) bs_st <= B_CE;
                    else begin mem_req <= 1; mem_we <= !rw; mem_addr <= phys; mem_wdata <= dout; bs_st <= B_MEM; rcnt <= 0; end
                end
            end
            B_MEM: begin
                if (rcnt == 0) begin if (mem_ack) begin mem_req <= 0; if (rw) cpu_din <= mem_rdata;
                    // v0.37（案 B）: 応答を見たクロックで、周期が満ちていればすぐ ce（cpu_din と ce は同じクロックで出るので CPU は両方を同時に見る）
                    if (cyc >= CE_PERIOD[5:0] - 6'd1) begin ce <= 1; cyc <= 0; bs_st <= B_WAIT0; end else bs_st <= B_CE; end end
                else begin   // I/O: 1 クロック後に読み値が確定（FDC/DMAC の組み合わせ読み出し）
                    if (rw) cpu_din <= lm ? ld_dout : io_rd; bs_st <= B_CE; end
            end
            B_CE: if (cyc >= CE_PERIOD[5:0] - 6'd1) begin ce <= 1; cyc <= 0; bs_st <= B_WAIT0; end   // v0.36: 前の ce から CE_PERIOD クロック経ってから
            B_WAIT0: bs_st <= B_WAIT1;
            B_WAIT1: if (!busy) bs_st <= B_PRES;
            default: bs_st <= B_RST;
            endcase
        end
    end
    // 動作 LED 用: FDC = レジスタ書き込みとデータ読み出し（ステータス ポーリングは除く）または ch1 の DMA 転送、HDD = $FDC0-$FDC3 のアクセスまたは ch2 の DMA 転送
    assign act = {((cpu_we_io | cpu_re_io) & (io_a[7:2] == 6'b110000)) | dack_rd[2] | dack_wr[2], (fdc_sel & (cpu_we_io | (cpu_re_io & io_a[2:0] == 3'd3))) | dack_rd[1] | dack_wr[1]};
    assign scr_cols = (c_r1 == 0) ? 8'd80 : {c_r1[6:0], 1'b0}; assign scr_rows = (c_r6 == 0) ? 8'd25 : c_r6; assign scr_start = {c_r12[1:0], c_r13, 1'b0};
    // 割り込み調査用カウンタ（IRQ = $FD03 != 0、FIRQ = main_firq。ベクタ読み = アドレス $FFF8 / $FFF6 の読み出しの立ち上がり）
    reg i_q, f_q, vi_q, vf_q; reg [7:0] n_irq, n_firq, n_vi, n_vf;
    wire irq_lv = (|fd03) | ~(&mb_irq_n); wire vi_a = vma & rw & (addr == 16'hFFF8); wire vf_a = vma & rw & (addr == 16'hFFF6);
    always @(posedge clk) begin
        if (!rstc_n) begin i_q <= 0; f_q <= 0; vi_q <= 0; vf_q <= 0; n_irq <= 0; n_firq <= 0; n_vi <= 0; n_vf <= 0; end
        else begin
            i_q <= irq_lv; f_q <= main_firq; vi_q <= vi_a; vf_q <= vf_a;
            if (irq_lv & ~i_q) n_irq <= n_irq + 8'd1; if (main_firq & ~f_q) n_firq <= n_firq + 8'd1;
            if (vi_a & ~vi_q) n_vi <= n_vi + 8'd1; if (vf_a & ~vf_q) n_vf <= n_vf + 8'd1;
        end
    end
    assign dbg_int = {fd03, r02, n_irq, n_firq, n_vi, n_vf};
endmodule
