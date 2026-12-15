// fm11_sub_v0.15.v  版: 0.15（v0.14 から: 割り込みの立つ・消える条件を回路図（App note PDF 252/254・261）と I/O 表（PDF 226・227）に合わせた。作成: 2026-12-14。設計: docs/FM11AD2P_irq_audit_v0.2.md
//   (1) キャンセル IRQ: $FD05 bit6 の 1 → 0 で FF をセットし、$AFE5 の読み出しとリセットでだけ解除（v0.14 は bit6 のレベルで、メインが bit6 を 0 に戻すと消えた）。
//   (2) $FD04 の読み出しでアテンション・Break を消さない。(3) $AFF3 の読み出しの副作用（アテンションの再送）を削除、リセット時 Ack ON。
//   (4) $AFE7 は書き込みでもアテンションを立てる。(5) $AFE4 への書き込みは無効。(6) Break は BRK_CLKS の間押した状態）
// fm11_sub_v0.14.v  版: 0.14（v0.13 から: バス追跡回路 sub_trace を外した（BSRAM 1 個と論理を削減）。SDRAM ROM／漢字 ROM の二重読み照合は v0.13 のまま。ポート tr_frz／tr_a／tr_q／tr_wp は上位との互換のため残し、tr_q と tr_wp は 0 固定。Matenro（Z80）移植の土台）
// fm11_sub_v0.13.v  版: 0.13（v0.12 から: SDRAM ROM／漢字 ROM の読みを二重読み照合に変更。同じ番地を 2 回続けて読み、一致した値だけを採用する。不一致は vr_mis で数える。実機の「漢字処理中に上位ビットが化ける」暴走への対策）
// fm11_sub_v0.12.v  版: 0.12（v0.11 から: 実機の暴走調査用に、sub CPU のバス追跡回路 sub_trace v0.1 を追加。観測のみで動作は v0.11 と同じ。ポート tr_frz / tr_a / tr_q / tr_wp、先読み済み判定 trc_pf を追加。設計: docs/FM11AD2P_subtrace_design_v0.1.md）
// fm11_sub_v0.11.v  版: 0.11（v0.10 から: BSRAM の同番地同時読み書きをなくす。sram・cvc・cva の clk 側同期読み出しは、同じクロックで同じ番地へ書くときだけ止める。
//   shr・ioc は分散 RAM に固定（syn_ramstyle）。v0.10 では合成が後段のレジスタを BSRAM に取り込み、衝突していた。
//   cvc・cva の vclk 側読み出し（表示用）は別クロックで止められないが、合成は読み出しポートごとに別の BSRAM を作るので、影響は表示用の写しだけ（CPU 側の写しは無関係）。
//   根拠: Gowin UG285-1.3.7E §3.3 注[1]「同じ番地への読み出しと書き込みを同時に行ってはならない」。合成の rw_check（SUG550 表 5-36）は読み出し値を補うだけで、書き込みは保証しない。docs/FM11AD2P_sdram_timing_verify_v0.2.md §6）
// fm11_sub_v0.10.v  版: 0.10（v0.9 から: r_e0/r_e4 等の宣言を CPU 接続より前に移動（暗黙宣言の警告の解消）。機能は同じ）
// fm11_sub_v0.9.v  版: 0.9（v0.8 から: 画面ダンプ用に、キャラクタ VRAM のコードを clk 側で読む第 3 ポート dv_a/dv_q を追加）
// fm11_sub_v0.8.v  版: 0.8（v0.7 から: 出力 kbd_inj。$AFE0 への最初の書き込み（nmi_mask 中）で 1 クロックのパルス）
// v0.7: キーボード（$AFE4/$AFEC/$AFED、サブ FIRQ、メイン $FD04 bit1 のブレーク）と漢字 ROM（$AFF4-$AFF7、SDRAM 0x140000）。rq_a を 19 ビットに拡張（bit18 = 漢字）。
// v0.6: ローダ・モードの画面窓用ポート lw_*（メイン CPU が $2000-$27FF に書く文字コードを、キャラクタ VRAM のコードに書き、アトリビュートは白 $07）を追加。
// v0.5: VRAM（$0000-$7FFF）を SDRAM のポート g_* に接続（GVUpg/GVUad/GVUct、E1 のプレーン別書き込み/保持/ゼロ）。$AFE1/E2/E3/E8/E9/EA/EB を実装。表示側へ GVDad/GVDpg/E2 を出力。
// v0.4: キャラクタ VRAM（$8000-$8FFF）を専用のデュアルクロック配列（コード/アトリビュート）にし、表示側ポート（vclk）と CRTC レジスタ出力を追加。サブ RAM は $9000-$AEFF（BSRAM 6 → 4）。
// v0.3: サブ ROM（ROM1/ROM2、BSRAM 10 個）を SDRAM 側へ移し、読み出し要求ポート + 1 バイト先読みに置き換えた。
// fm11_sub_v0.4.v  版: 0.1  作成: 2026-12-06  ライセンス: MIT
// サブシステム側: サブ CPU（自作コア mc6809u、ce 駆動）+ サブ RAM + サブ ROM + I/O（$AFxx）+ 共有 RAM 128 B + メイン側レジスタ（$FD04/$FD05/$FD20-22）。
// 仕様の基準: エミュレータ emulator/Fm11gtk/src/SubCpu.cpp（GetMemByte/SetMemByte/GetIoByte/SetIoByte/SimONE）と MainCpu.cpp の $FD04/$FD05。
// サブのメモリ・マップ:
//   $0000-$7FFF VRAM（この版はスタブ: 書き込み無視、読み出し 0。映像は別途）
//   $8000-$9F7F, $A000-$AEFF サブ RAM（BSRAM 11.75 KB）、$9F80-$9FFF 共有 RAM（メインの $FC80-$FCFF）
//   $AF00-$AFFF I/O + RAM（256 B のレジスタ兼 RAM。特別なアドレスは下記）
//   $B000-$BFFF サブ ROM（ローダ窓 1）、$C000-$FFFF サブ ROM（ローダ窓 2）
// リセット: $FD04 = 0（コールドスタート。エミュレータ SimRESET(FALSE)）。Break キー付きリセット（$FD04 = 2）は未実装。
// 未実装（スタブ）: VRAM、漢字 ROM（$AFF6/$AFF7）、キーボード（$AFE4/$AFEC/$AFED、FIRQ）、RTC、$AFE6 の垂直同期は「読むたびに反転」。
// エミュレータが NMI 解除時に 'P' キーを注入する処理（KeyCode 0x0050）は未実装。
`timescale 1ns/1ps
module fm11_sub #(parameter SUB_CE = 27, parameter NMI_CLKS = 1080000, parameter BRK_CLKS = 2700000,
    parameter UCODE_FILE = "ucode_v0.1.hex", parameter ENTRY_FILE = "entry_v0.1.hex", parameter ROUTES_FILE = "routes_v0.1.hex")(
    input  wire clk, input wire rst_n,
    // ローダ窓（1 = $B000 4 KB、2 = $C000 16 KB）
    // サブ ROM は SDRAM 側（ローダは SDRAM アービタへ直接書く）。ここは読み出し要求のみ: 1 クロックの rq_req + rq_a、しばらく後に 1 クロックの rq_ack + rq_d。常に未完了は 1 件。
    // rq_a = {ROM2?1:0, ROM2 ? addr[13:0] : {2'b00, addr[11:0]}}（ROM1 は 0〜$FFF、ROM2 は 0x4000〜0x7FFF）。ローダの書き込みはサブがリセット中に行うこと。
    output reg rq_req, output reg [18:0] rq_a, input wire rq_ack, input wire [7:0] rq_d, output reg [15:0] vr_mis,
    // メイン側レジスタ（$FD04/$FD05/$FD20-22）。we/re は 1 クロックのパルス、a は $FDxx の下位 8 ビット、q は a に対する読み出し値（組み合わせ）
    input  wire m_we, input wire m_re, input wire [7:0] m_a, input wire [7:0] m_d, output reg [7:0] m_q, output wire m_sel,
    output wire main_firq,                      // $FD04 != 0（アテンション/ブレーク。メイン CPU の FIRQ）
    // 共有 RAM（メイン側ポート）: アドレス = $FC80 からのオフセット（7 ビット）
    input  wire [6:0] sh_a, input wire sh_we, input wire [7:0] sh_wd, output wire [7:0] sh_rd,
    input  wire mode400,                        // ModeSw bit0（200/400 ライン）
    // VRAM（SDRAM ポート。1 クロックの g_req → 後で 1 クロックの g_ack）と表示用レジスタ
    output reg g_req, output reg g_we, output reg [15:0] g_wa, output reg [2:0] g_be, output reg [23:0] g_wd, input wire g_ack, input wire [23:0] g_rd,
    output wire [14:0] gvd_ad, output wire [7:0] gopt,
    input wire lw_we, input wire [10:0] lw_a, input wire [7:0] lw_d,   // ローダ画面窓（1 クロックの書き込みパルス）
    output reg  beep,
    input  wire k_v, input wire [7:0] k_ec, input wire [7:0] k_ed, input wire k_e4set, input wire brk_set,   // キーボード（fm11_kbd）
    output reg  ed_rd, output wire e4b0,
    output wire [15:0] sub_pc, output wire sub_unimpl, output reg kbd_inj,
    input  wire tr_frz, input wire [6:0] tr_a, output wire [31:0] tr_q, output wire [6:0] tr_wp,   // v0.12: バス追跡（sub_trace）
    // 映像（キャラクタ VRAM の表示側ポートと CRTC レジスタ。vclk = ピクセル・クロック）
    input  wire vclk, input wire [10:0] cv_a, output reg [7:0] cv_code, output reg [7:0] cv_attr,
    input wire [10:0] dv_a, output reg [7:0] dv_q,
    output reg [7:0] crtc_r1, crtc_r6, crtc_r10, crtc_r11, crtc_r12, crtc_r13, crtc_r14, crtc_r15, output wire e0b5);

    reg [7:0] r_e0, r_e4, r_e6, r_ec, r_ed, r_ee, r_f4;   // 特別なセルは個別のレジスタ
    // ---------------- CPU ----------------
    wire [15:0] addr; wire [7:0] dout; wire rw, vma, lic, bs, ba, busy, unimpl;
    reg  [7:0] din; reg ce; reg irq_n, nmi_n, halt_n, reset_n;
    wire [15:0] o_upc, o_pc, o_x, o_y, o_u, o_s; wire [7:0] o_a, o_b, o_dp, o_cc;
    mc6809u #(.UCODE_FILE(UCODE_FILE), .ENTRY_FILE(ENTRY_FILE), .ROUTES_FILE(ROUTES_FILE)) cpu(
        .clk(clk), .ce(ce), .din(din), .irq_n(irq_n), .firq_n(~(r_e4 != 8'h00)), .nmi_n(nmi_n), .halt_n(halt_n), .reset_n(reset_n),
        .addr(addr), .dout(dout), .rw(rw), .vma(vma), .lic(lic), .bs(bs), .ba(ba), .busy(busy), .unimpl(unimpl),
        .o_upc(o_upc), .o_pc(o_pc), .o_x(o_x), .o_y(o_y), .o_u(o_u), .o_s(o_s), .o_a(o_a), .o_b(o_b), .o_dp(o_dp), .o_cc(o_cc));
    assign e4b0 = r_e4[0];
    assign sub_pc = o_pc; assign sub_unimpl = unimpl;
    assign tr_q = 32'd0; assign tr_wp = 7'd0;   // v0.14: 追跡回路なし（ポートは互換のために残す）

    // ---------------- メモリ ----------------
    reg [7:0] sram [0:8191];                     // $9000-$AEFF（インデックス = addr[12:0]: $9000-$9FFF → 0x1000-0x1FFF、$A000-$AEFF → 0x0000-0x0EFF）
    reg [7:0] cvc [0:2047]; reg [7:0] cva [0:2047];   // キャラクタ VRAM $8000-$8FFF（偶数 = コード、奇数 = アトリビュート）。CPU 側 + 表示側（vclk）の 2 読み出しポート
    reg [7:0] shr  [0:127] /* synthesis syn_ramstyle = "distributed_ram" */;                      // 共有 RAM
    reg [7:0] ioc  [0:255] /* synthesis syn_ramstyle = "distributed_ram" */;                      // $AF00-$AFFF のうち特別でないセル（書き込みポート 1、読み出しポート 1）
    reg [7:0] crtc [0:31];
    always @(posedge vclk) begin cv_code <= cvc[cv_a]; cv_attr <= cva[cv_a]; end
    always @(posedge clk) if (!((lw_we | cvc_we) && (lw_we ? lw_a : cv_wa) == dv_a)) dv_q <= cvc[dv_a];   // 同番地への書き込みと同時に読まない
    assign e0b5 = r_e0[5];
    reg [7:0] r_e1, r_e2, r_e3, r_e8, r_ea; reg [14:0] r_gvu_ad, r_gvd_ad; reg g_pend, g_prd;
    assign gvd_ad = r_gvd_ad; assign gopt = r_e2;
    reg        ioc_we; reg [7:0] ioc_wa, ioc_wd; reg crtc_we; reg [4:0] crtc_wa; reg [7:0] crtc_wd;
    reg [7:0] sram_q, cvc_q, cva_q; reg cvc_we, cva_we; reg [10:0] cv_wa; reg [7:0] cv_wd;
    reg        sram_we; reg [13:0] sram_wa; reg [7:0] sram_wd;
    always @(posedge clk) begin
        if (!(sram_we && sram_wa[12:0] == addr[12:0])) sram_q <= sram[addr[12:0]];   // 同番地への書き込みと同時に読まない（UG285 §3.3 注[1]）
        if (sram_we) sram[sram_wa[12:0]] <= sram_wd;
        if (!((lw_we | cvc_we) && (lw_we ? lw_a : cv_wa) == addr[11:1])) cvc_q <= cvc[addr[11:1]];
        if (!((lw_we | cva_we) && (lw_we ? lw_a : cv_wa) == addr[11:1])) cva_q <= cva[addr[11:1]];
        // 書き込みポートは 1 つ（BSRAM 推論のため）: ローダ画面窓（サブはリセット保持中）を優先
        if (lw_we | cvc_we) cvc[lw_we ? lw_a : cv_wa] <= lw_we ? lw_d : cv_wd;
        if (lw_we | cva_we) cva[lw_we ? lw_a : cv_wa] <= lw_we ? 8'h07 : cv_wd;
    end
    // sram のインデックスは addr - $8000（0〜$2EFF）。addr[15]=1 のとき addr[13:0] で足りる（$8000-$AEFF は bit15 = 1、bit14 = 0）
    // 共有 RAM: サブ側 $9F80-$9FFF（addr[6:0]）、メイン側 sh_a
    reg  sh_we_s; reg [6:0] sh_wa_s; reg [7:0] sh_wd_s;
    // 書き込みポートは 1 つ: メインが優先。重なったらサブの書き込みを 1 クロック保留
    reg sp_pend; reg [6:0] sp_a; reg [7:0] sp_d;
    wire sw_main = sh_we; wire sw_sub = sp_pend | sh_we_s;
    wire [6:0] sw_sa = sp_pend ? sp_a : sh_wa_s; wire [7:0] sw_sd = sp_pend ? sp_d : sh_wd_s;
    always @(posedge clk) begin
        if (sw_main) shr[sh_a] <= sh_wd; else if (sw_sub) shr[sw_sa] <= sw_sd;
        if (ioc_we) ioc[ioc_wa] <= ioc_wd;
        if (crtc_we) begin
            crtc[crtc_wa] <= crtc_wd;
            case (crtc_wa) 5'd1: crtc_r1 <= crtc_wd; 5'd6: crtc_r6 <= crtc_wd; 5'd10: crtc_r10 <= crtc_wd; 5'd11: crtc_r11 <= crtc_wd; 5'd12: crtc_r12 <= crtc_wd;
                5'd13: crtc_r13 <= crtc_wd; 5'd14: crtc_r14 <= crtc_wd; 5'd15: crtc_r15 <= crtc_wd; default: ; endcase
        end
    end
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin sp_pend <= 0; sp_a <= 0; sp_d <= 0; end
        else if (sw_main && sw_sub) begin sp_pend <= 1; sp_a <= sw_sa; sp_d <= sw_sd; end
        else sp_pend <= 0;
    end
    assign sh_rd = shr[sh_a];
    integer q;
    initial begin for (q = 0; q < 256; q = q + 1) ioc[q] = 8'h00; for (q = 0; q < 32; q = q + 1) crtc[q] = 8'h00; crtc_r1 = 8'd40; crtc_r6 = 8'd25; crtc_r10 = 0; crtc_r11 = 0; crtc_r12 = 0; crtc_r13 = 0; crtc_r14 = 0; crtc_r15 = 0; for (q = 0; q < 128; q = q + 1) shr[q] = 8'h00; end

    // ---------------- メイン/サブ間の状態（エミュレータの FD04/FX04/FD05/FX05/FY05）----------------
    reg [7:0] fd04, fx04, fx05; reg busy_f, fy05; reg [7:0] atd [0:2];
    reg nmi_mask; reg [20:0] nmi_cnt; reg [6:0] nmi_hold;
    reg can_ff; reg [21:0] brk_cnt;   // v0.15: キャンセル IRQ の FF（回路図 M230）、Break キーの押下時間
    assign main_firq = (fd04 != 8'h00);
    assign m_sel = (m_a == 8'h04) || (m_a == 8'h05) || (m_a >= 8'h20 && m_a <= 8'h22);
    always @* case (m_a)
        8'h04: m_q = fd04;
        8'h05: m_q = {busy_f, 7'd0};
        8'h20: m_q = atd[0]; 8'h21: m_q = atd[1]; 8'h22: m_q = atd[2];
        default: m_q = 8'h00;
    endcase

    // ---------------- ce 生成とアクセス処理 ----------------
    reg [5:0] cnt; reg busy_d, acc; reg [3:0] rst_c;
    wire fell = busy_d & ~busy;
    wire sub_int_pend = can_ff | (nmi_hold != 0);
    // 注: $8000-$AEFF のうち $9F80-$9FFF は共有。$AF00-$AFFF は I/O。$B000- は ROM。以下の関数で判定する
    wire a_vram = ~addr[15];
    wire [14:0] vsum = r_gvu_ad + addr[14:0];
    wire [15:0] vwa = {r_e3[4:3], 14'd0} + {1'b0, vsum};
    wire [1:0] vct = (r_e1[7:6] == 2'b11) ? 2'd2 : r_e1[7:6];
    wire a_cv   = (addr[15:12] == 4'h8);
    wire a_ram  = (addr[15:12] == 4'h9 && addr[11:7] != 5'b11111) || (addr[15:12] == 4'hA && addr[11:8] != 4'hF);
    wire a_shr  = (addr[15:12] == 4'h9) && (addr[11:7] == 5'b11111);
    wire a_io   = (addr[15:8] == 8'hAF);
    wire a_rom1 = (addr[15:12] == 4'hB);
    wire a_rom2 = (addr[15:14] == 2'b11);
    wire [7:0] ia = addr[7:0];
    // ---- SDRAM 上のサブ ROM 読み出し（要求 1 件 + 順次 1 バイト先読み）----
    wire [18:0] rom_a = a_rom2 ? {4'b0000, 1'b1, addr[13:0]} : {7'b0000000, addr[11:0]};
    // ---- 漢字 ROM（$AFF4/$AFF5 = グリフ番号、$AFF6/$AFF7 = 左/右バイト。エミュレータ準拠: 左 = 偶数、右 = 奇数のオフセット、各 2 ずつ進む）----
    reg [12:0] kan_g; reg [5:0] kan_l, kan_r;
    wire a_kl = a_io && (ia == 8'hF6) && !r_f4[7] && !kan_l[5];
    wire a_kr = a_io && (ia == 8'hF7) && !r_f4[7] && !kan_r[5];
    wire [18:0] kan_a = {1'b1, kan_g, a_kl ? kan_l[4:0] : kan_r[4:0]};
    reg rom_pend; reg [18:0] rom_pa; reg rq_busy; reg [18:0] rq_tag; reg pf_v; reg [18:0] pf_a; reg [7:0] pf_d; reg vr_2; reg [7:0] vr_d1;
    wire pf_hit = pf_v && (pf_a == rom_pa);
    reg [7:0] rdv;
    always @* begin
        rdv = 8'h00;
        if (a_cv) rdv = addr[0] ? cva_q : cvc_q;
        else if (a_ram) rdv = sram_q;
        else if (a_shr) rdv = shr[addr[6:0]];
        else if (a_io) begin
            rdv = ioc[ia];
            case (ia)
                8'hE0: rdv = {r_e0[7:1], ~busy_f};
                8'hE4: rdv = r_e4;
                8'hE5: rdv = 8'h00;
                8'hE6: rdv = (r_e6 ^ 8'h84) | 8'h20 | (mode400 ? 8'h40 : 8'h00);
                8'hE7: rdv = 8'h00;
                8'hEC: rdv = r_ec;
                8'hED: rdv = r_ed;
                8'hEE: rdv = r_ee;
                8'hEF: rdv = crtc[r_ee[4:0]];
                8'hF4: rdv = r_f4;
                8'hF3: rdv = fx04;
                8'hF6: rdv = 8'h00;
                8'hF7: rdv = r_f4[7] ? 8'hFF : 8'h01;
                8'hF8, 8'hF9: rdv = 8'h00;
                default: ;
            endcase
        end
    end

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            g_req <= 0; g_we <= 0; g_wa <= 0; g_be <= 0; g_wd <= 0; g_pend <= 0; g_prd <= 0; r_e1 <= 0; r_e2 <= 0; r_e3 <= 0; r_e8 <= 0; r_ea <= 0; r_gvu_ad <= 0; r_gvd_ad <= 0;
            rq_req <= 0; rq_a <= 0; rom_pend <= 0; rom_pa <= 0; rq_busy <= 0; rq_tag <= 0; pf_v <= 0; pf_a <= 0; pf_d <= 0; vr_2 <= 0; vr_d1 <= 0; vr_mis <= 0; kan_g <= 0; kan_l <= 6'd32; kan_r <= 6'd33; ed_rd <= 0;
            ce <= 0; cnt <= 0; busy_d <= 0; acc <= 0; rst_c <= 0; reset_n <= 0; din <= 8'hFF; irq_n <= 1; nmi_n <= 1; halt_n <= 1;
            fd04 <= 8'h00; fx04 <= 8'h80; can_ff <= 0; brk_cnt <= 0; fx05 <= 0; busy_f <= 1; fy05 <= 0; nmi_mask <= 1; nmi_cnt <= 0; nmi_hold <= 0; beep <= 0;
            atd[0] <= 0; atd[1] <= 0; atd[2] <= 0; sram_we <= 0; cvc_we <= 0; cva_we <= 0; cv_wa <= 0; cv_wd <= 0; sh_we_s <= 0; ioc_we <= 0; crtc_we <= 0; r_e0 <= 0; r_e4 <= 0; r_e6 <= 0; r_ec <= 0; r_ed <= 0; r_ee <= 0; r_f4 <= 0; ioc_wa <= 0; ioc_wd <= 0; crtc_wa <= 0; crtc_wd <= 0; sram_wa <= 0; sram_wd <= 0; sh_wa_s <= 0; sh_wd_s <= 0;
        end else begin
            rq_req <= 0; g_req <= 0; ed_rd <= 0;
            ce <= 0; busy_d <= busy; acc <= fell; sram_we <= 0; cvc_we <= 0; cva_we <= 0; sh_we_s <= 0; ioc_we <= 0; crtc_we <= 0;
            // リセット: ce を数回与えながら reset_n を下げておく
            if (!reset_n) begin
                if (!busy && !ce && cnt >= SUB_CE - 1) begin ce <= 1; cnt <= 0; rst_c <= rst_c + 4'd1; if (rst_c == 4'd7) reset_n <= 1; end else cnt <= cnt + 6'd1;
            end else if (!busy && !ce && !acc && !rom_pend && !g_pend && cnt >= SUB_CE - 1) begin ce <= 1; cnt <= 0; end
            else if (cnt != 6'd63) cnt <= cnt + 6'd1;
            kbd_inj <= 0;
            // NMI（約 20 ms ごと。サブ ROM が $AFE0 を初めて書くまでマスク）
            if (!nmi_mask) begin
                if (nmi_cnt >= NMI_CLKS - 1) begin nmi_cnt <= 0; nmi_hold <= 7'd100; end else nmi_cnt <= nmi_cnt + 21'd1;
            end
            if (nmi_hold != 0) begin nmi_hold <= nmi_hold - 7'd1; nmi_n <= 0; end else nmi_n <= 1;
            irq_n <= ~can_ff;   // v0.15: *SIRQ = M230 の Q̄
            // 停止: メインの HALT 要求、または「Ready で $AFE0 を読んだ後の割り込み待ち」（fy05）
            halt_n <= ~(fx05[7] | (fy05 & ~sub_int_pend));
            if (fy05 & sub_int_pend) fy05 <= 0;
            // ---- メイン側レジスタ ----
            if (m_we) begin
                if (m_a == 8'h04) begin fd04[0] <= 0; fx04 <= 8'h80; end
                if (m_a == 8'h05) begin fx05 <= m_d; if (m_d[7]) begin busy_f <= 1; fy05 <= 0; end
                    if (fx05[6] & ~m_d[6]) can_ff <= 1'b1;   // v0.15: *CANCEL（LS175 の Q̄）の立ち上がり = bit6 が 1 → 0 で M230 がセット
                end
            end
            // v0.15: $FD04 の読み出しでは何も消さない（回路図 PDF 254: 読み出しは LS240 の読み返し。アテンションは *ATNACK = 書き込みでだけ解除）
            // ---- サブ CPU のバス・アクセス（busy が 1 → 0 になった次のクロックで処理）----
            if (acc && vma) begin
                din <= rdv;
                if (rw) begin
                    if (a_io) case (ia)
                        8'hE0: if (busy_f == 0) fy05 <= 1;
                        8'hE4: r_e4 <= 8'h00;
                        8'hE5: can_ff <= 0;   // v0.15: *CANIRQ で M230 をクリア（メイン側の $FD05 ラッチには触れない）
                        8'hE6: r_e6 <= (r_e6 ^ 8'h84) | 8'h20 | (mode400 ? 8'h40 : 8'h00);
                        8'hE7: begin fd04[0] <= 1; fx04 <= 0; end
                        8'hEC: r_ec <= 8'h00;
                        8'hED: begin r_ed <= 8'h00; ed_rd <= 1; end
                        8'hF3: ;   // v0.15: 読み出しの副作用なし（bit7 = メインの Ack。App note PDF 227）
                        8'hF8, 8'hF9: beep <= 1;
                        default: ;
                    endcase
                end else begin
                    if (a_vram) begin
                        g_req <= 1; g_we <= 1; g_wa <= vwa; g_pend <= 1; g_prd <= 0;
                        g_be <= r_e1[2:0] | ~r_e1[5:3];
                        g_wd <= {r_e1[2] ? dout : 8'h00, r_e1[1] ? dout : 8'h00, r_e1[0] ? dout : 8'h00};
                    end
                    else if (a_cv) begin if (addr[0]) cva_we <= 1; else cvc_we <= 1; cv_wa <= addr[11:1]; cv_wd <= dout; end
                    else if (a_ram) begin sram_we <= 1; sram_wa <= addr[13:0]; sram_wd <= dout; end
                    else if (a_shr) begin sh_we_s <= 1; sh_wa_s <= addr[6:0]; sh_wd_s <= dout; end
                    else if (a_io) case (ia)
                        8'hE0: begin
                            if (nmi_mask) begin nmi_mask <= 0; nmi_cnt <= 0; kbd_inj <= 1; end
                            if (dout[0]) begin busy_f <= 0; fy05 <= 1; end else busy_f <= 1;
                            r_e0 <= dout;
                        end
                        8'hE1: begin r_e1 <= dout; ioc_we <= 1; ioc_wa <= ia; ioc_wd <= dout; end
                        8'hE2: begin r_e2 <= dout; ioc_we <= 1; ioc_wa <= ia; ioc_wd <= dout; end
                        8'hE3: begin r_e3 <= dout; ioc_we <= 1; ioc_wa <= ia; ioc_wd <= dout; end
                        8'hE8: begin r_e8 <= dout; ioc_we <= 1; ioc_wa <= ia; ioc_wd <= dout; end
                        8'hE9: begin r_gvu_ad <= {r_e8[6:0], dout[7:1], 1'b0}; ioc_we <= 1; ioc_wa <= ia; ioc_wd <= dout; end
                        8'hEA: begin r_ea <= dout; ioc_we <= 1; ioc_wa <= ia; ioc_wd <= dout; end
                        8'hEB: begin r_gvd_ad <= {r_ea[6:0], dout}; ioc_we <= 1; ioc_wa <= ia; ioc_wd <= dout; end
                        8'hE7: begin fd04[0] <= 1; fx04 <= 0; end   // v0.15: アテンションは R/W どちらのアクセスでも立つ（App note PDF 226: Don't Care）
                        8'hEC, 8'hED, 8'hF7: ;
                        8'hEF: begin crtc_we <= 1; crtc_wa <= r_ee[4:0]; crtc_wd <= dout; end
                        8'hE4: ;   // v0.15: $AFE4 は読み出し専用（App note PDF 226）。書いても FIRQ は立たない
                        8'hE6: r_e6 <= dout;
                        8'hEE: r_ee <= dout;
                        8'hF4: r_f4 <= dout;
                        8'hF5: begin if (!r_f4[7]) begin kan_g <= {r_f4[4:0], dout}; kan_l <= 6'd0; kan_r <= 6'd1; end ioc_we <= 1; ioc_wa <= ia; ioc_wd <= dout; end
                        8'hF0, 8'hF1, 8'hF2: atd[ia[1:0]] <= dout;
                        8'hF8: beep <= 0;
                        8'hF9: beep <= 0;
                        default: begin ioc_we <= 1; ioc_wa <= ia; ioc_wd <= dout; end
                    endcase
                end
            end else if (acc) din <= 8'hFF;
            if (acc && vma && rw && a_vram) begin g_req <= 1; g_we <= 0; g_wa <= vwa; g_pend <= 1; g_prd <= 1; end
            if (g_ack) begin g_pend <= 0; if (g_prd) din <= (vct == 2'd0) ? g_rd[7:0] : (vct == 2'd1) ? g_rd[15:8] : g_rd[23:16]; end
            // ---- SDRAM ROM: 応答の取り込みと要求の発行 ----
            if (rq_ack) begin   // v0.13: 二重読み照合。1 回目は保持して同じ番地を再要求、2 回目以降は直前の値と一致したら採用、不一致なら数えて再読み
                if (vr_2 && rq_d == vr_d1) begin rq_busy <= 0; vr_2 <= 0; pf_v <= 1; pf_a <= rq_tag; pf_d <= rq_d; end
                else begin
                    if (vr_2 && vr_mis != 16'hFFFF) vr_mis <= vr_mis + 16'd1;
                    vr_2 <= 1; vr_d1 <= rq_d; rq_req <= 1; rq_a <= rq_tag;
                end
            end
            if (acc && vma && rw && (a_rom1 || a_rom2)) begin rom_pend <= 1; rom_pa <= rom_a; end
            else if (acc && vma && rw && (a_kl || a_kr)) begin rom_pend <= 1; rom_pa <= kan_a; if (a_kl) kan_l <= kan_l + 6'd2; else kan_r <= kan_r + 6'd2; end
            else if (rom_pend) begin
                if (pf_hit) begin
                    din <= pf_d; rom_pend <= 0;
                    if (!rq_busy) begin rq_req <= 1; rq_a <= rom_pa + 19'd1; rq_tag <= rom_pa + 19'd1; rq_busy <= 1; pf_v <= 0; end   // 次のバイトを先読み
                end else if (!rq_busy && !rq_ack) begin
                    rq_req <= 1; rq_a <= rom_pa; rq_tag <= rom_pa; rq_busy <= 1; pf_v <= 0;
                end
            end
            // ---- キーボード（アクセス処理より後に書いて優先させる）----
            if (k_v) begin r_ec <= k_ec; r_ed <= k_ed; end
            if (k_e4set) r_e4[0] <= 1'b1;
            // v0.15: Break は「押している間」の状態（回路図 PDF 254: *STOPKEY を直接読み、*FIRQ1 も直結）。キーの離しが来ないので BRK_CLKS の間押したとみなす
            if (brk_set) brk_cnt <= BRK_CLKS[21:0]; else if (brk_cnt != 0) brk_cnt <= brk_cnt - 22'd1;
            fd04[1] <= brk_set | (brk_cnt > 22'd1);
        end
    end
endmodule
