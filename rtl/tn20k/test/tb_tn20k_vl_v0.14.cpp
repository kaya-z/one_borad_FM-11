// tb_tn20k_vl_v0.14.cpp  版: 0.14（v0.13 から: 環境変数 NOPK=1 でページ送りの CR 送信（PAGEKEY）をしない。引数なしの dhry（10 秒以上、画面が静か）用。作成: 2026-12-19）
// tb_tn20k_vl_v0.13.cpp  版: 0.13（v0.12 から: LOGSTEP の段で、見出しが画面に現れてからプロンプトに戻るまでの間、メインの PC（毎 sys54 クロック）と、メインの I/O の読み・書きの番地（$FD00 台）の度数を数え、戻ったところで [PC]・[PCBIN]・[IOR]・[IOW] 行に出す。作成: 2026-12-19）
// tb_tn20k_vl_v0.12.cpp  版: 0.12（v0.11 から: 実行中の段で、サブの描画・共有 RAM 書き込みが 1.5 秒止まり、プロンプトも出ていなければ、ページ送りの CR を送る（[EV] PAGEKEY）。ページ送りの待ちを含む総時間は、PAGEKEY の時間を引いて読む。作成: 2026-12-19）
// tb_tn20k_vl_v0.11.cpp  版: 0.11（v0.10 から: OS-9 の画面出力の遅れの測定用。環境変数 DRV=1 で、画面（サブのキャラクタ VRAM）を見ながらキーを自動入力する。
//   STEPS="待ち文字列=キー|..."（待ち文字列が空か "PROMPT" なら、OS-9 のプロンプト "OS9:" が単独で現れるのを待つ）。キーは 50 ms 間隔で送り、最後に CR。
//   LOGSTEP=n（既定 最後）の段の間、[EV] 行でメインの $FD01 読み出し・$FD05 書き込み・共有 RAM 書き込み、サブのキャラクタ VRAM 書き込みを時刻（54 MHz クロック数）付きで出す。
//   SNAP=秒（既定 5）ごとに画面の文字を [SCR] で出す。ROM・ディスクの内容を保存するものではない。作成: 2026-12-19）
// tb_tn20k_vl_v0.10.cpp  版: 0.10（v0.9 から: ZCNT=1 のとき、Z80 の SDRAM 要求の待ちの内訳を 0.1 秒ごとに [ZA] で出す。z ポートが要求中で未応答の各クロックを、
//   調停（sdram_ports）がそのとき処理している相手で分ける: main / rom（サブ ROM）/ g（サブ VRAM）/ v（映像）/ self（Z80 自身。リフレッシュ待ちを含む）/ gap / idle。
//   ほかに z の許可回数、メインの応答回数、Z80 が止まっている間に窓（6809 側）がボードの RAM を使っていたクロック数。作成: 2026-12-15）
// tb_tn20k_vl_v0.9.cpp  版: 0.9（v0.8 から: 環境変数 ZCNT=1 で、Z80 ボードの実効速度を 0.1 秒ごとに出す（Z80 がリセット中は数えず、アクセスがあった区間だけ出す）。[Z] 有効 T（cen_raw かつ zstall でない）、cen_raw の回数、zstall のクロック数、メモリ・アクセス数（zstall の立ち上がり）。作成: 2026-12-14）
// tb_tn20k_vl_v0.8.cpp  版: 0.8（v0.7 から: 環境変数 B5=1 で、FD03 bit5 の源（mdc_irq、fdc_irq、$FD2C bit3、FDC のコマンド）の変化を出す。作成: 2026-12-13）
// tb_tn20k_vl_v0.7.cpp  版: 0.7（v0.6 から: 環境変数 CCPC = PC の範囲で CC 窓の出力を絞る。v0.6 は OS-9 の待ちループで I が頻繁に変わり、窓の始め 0.75 秒で 4000 行に達した。作成: 2026-12-13）
// tb_tn20k_vl_v0.6.cpp  版: 0.6（v0.5 から: 環境変数 DUMP で、終了時に SDRAM モデルの範囲をファイルへ書く。画面を見ずに結果を照合するため。作成: 2026-12-13）
// tb_tn20k_vl_v0.5.cpp  版: 0.5（v0.4 から: 環境変数 CCA/CCB（秒）で、CPU の CC・FD03・PC を窓の間に出力（CC の I・F ビット、FD03 bit0 の変化と 0.25 秒ごと。v0.6 で、全変化から I・F に絞った）。--public-flat-rw でビルドする。作成: 2026-12-13）
// tb_tn20k_vl_v0.4.cpp  版: 0.4（v0.3 から: 環境変数 KEYABS = 1 で、KEYAT の秒を、開始からの秒にする。OS-9 の起動試験用） / 旧 0.3: tb_tn20k_vl_v0.3.cpp  版: 0.3（v0.2 から: 実クロック。sys54（54 MHz）と pclk（25.2 MHz）を別々に与える。時間の単位 = 1/756 MHz（1.323 ns）で、
//   sys54 の周期 = 14 単位、pclk の周期 = 30 単位（比 7:15 は実機と同じ）。環境変数 PHASE（0〜29）で pclk の位相を sys54 に対してずらす。
//   gw_prim_vl_v0.3.v（GW_REALCLK）と sim_tn20k_wrap_v0.2.sv（pclk_ext）と組で使う。HANGEXIT（既定 1）: キーを送り終えた後、
//   main が $F4FB-F504 で sub の PC 下限が $8000 未満の行が 3 行続いたら "HANG" を表示して終わる（DEMO 停止の検出）。以下 v0.2 の説明:
// tb_tn20k_vl_v0.2.cpp  版: 0.2（v0.1 から: 出力ピンの照合用ハッシュ。HASHLOG=<ファイル> で、毎クロックの出力ピン（SDRAM・DQ 網・SD・UART）を畳み込んだ値を 65536 クロックごとに書く。
//   RTL とネットリストは遅延ゼロ・同じ試験台なので、論理が等価ならクロック単位で一致する。最初に食い違う区間が分かる。TRACE=<開始クロック>:<終了クロック> でその間の出力ピンを毎クロック表示）
// tb_tn20k_vl_v0.1.cpp  版: 0.1  作成: 2026-12-10  ライセンス: MIT
// Tang Nano 20K トップ（tn20k_top）を実機と同じピンでつないだ試験台。RTL と配置配線後ネットリスト（fm11.vo）の両方を同じ台で動かす。
// 目的: 配置配線しだいで F-BASIC が止まる不具合（docs/FM11AD2P_sdram_timing_verify §5）が、ネットリストの論理（遅延ゼロ）で再現するかを確かめる。
//   再現する → 合成・配置配線後の論理が RTL と違う（機能の問題）。再現しない → 遅延（STA の対象外）の問題。
// 構成（いずれも 1 ティック = sys54 の 1 周期。rPLL は機能スタブで CLKOUT = CLKOUTP = sys_clk）:
//   - SD カード（SPI、SDHC）: tb_ldr_vl_v0.3 のモデルを流用。+IMG= の FAT32 イメージ。
//   - SDRAM（ピン単位、CL=2、BL=1）: tb_sdram_vl_v0.5 のモデルを流用。DQ は包み sim_tn20k_wrap_v0.1.sv 経由（dq_ext/dq_ext_en/dq_pin）。コマンドは登録の次のエッジで取り込み、データは登録から 3 クロック目のエッジで FPGA が取り込む。
//   - キーボード UART（uart_rx へ 115200 bps = 468 クロック/ビット）: 実機の ptrial と同じ送り方。
//   - デバッグ UART（uart_tx から 468 クロック/ビットで受信）: 行を "[t 秒] 行" で表示する。実機ログ（ulog）と同じ形式で比較できる。
// 引数: +IMG=<sd.img>  環境変数: TMAX（模擬秒、既定 70）、KEYAT（"F4FB を最初に見てからの秒:16 進バイト,..." 既定 "1:0d,7:0d,13:0d"）
#include VTOP_H
#include "Vsim_top___024root.h"
#include "verilated.h"
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <cstdint>
#include <string>
#include <vector>
static VTOP* t;
static const double FCLK = 54.0e6;
static long now = 0;
// ---------------- SDRAM ----------------
static const int CL = 2;
static std::vector<uint32_t> mem(1 << 21);
static int act_row[4]; static bool bank_open[4];
struct Rd { long due; uint32_t data; }; static std::vector<Rd> rds;
static uint32_t dq_in = 0; static long sd_errs = 0;
static void sd_err(const char* m) { if (sd_errs < 20) printf("SDRAM MODEL ERROR @%ld: %s\n", now, m); sd_errs++; }
static void sdram_step() {
    int cs = t->O_sdram_cs_n, ras = t->O_sdram_ras_n, cas = t->O_sdram_cas_n, we = t->O_sdram_wen_n, ba = t->O_sdram_ba, a = t->O_sdram_addr;
    uint32_t dq_o = t->dq_pin;   // 前のエッジ後の網の値（SDRAM が駆動していなければ FPGA の値）
    if (!cs && t->O_sdram_cke) {
        int c = (ras << 2) | (cas << 1) | we;
        if (c == 3) { if (bank_open[ba]) sd_err("ACT to open bank"); bank_open[ba] = true; act_row[ba] = a; }
        else if (c == 5 || c == 4) {
            if (!bank_open[ba]) sd_err("RD/WR to closed bank");
            uint32_t idx = ((uint32_t)ba << 19) | ((uint32_t)act_row[ba] << 8) | (a & 0xFF);
            if (c == 5) rds.push_back({now + CL, mem[idx]});
            else {
                uint32_t m = mem[idx]; int dqm = t->O_sdram_dqm;
                for (int i = 0; i < 4; i++) if (!((dqm >> i) & 1)) m = (m & ~(0xFFu << (8 * i))) | (dq_o & (0xFFu << (8 * i)));
                mem[idx] = m;
            }
            if ((a >> 10) & 1) bank_open[ba] = false;
        } else if (c == 2) { if (a & 0x400) for (int i = 0; i < 4; i++) bank_open[i] = false; else bank_open[ba] = false; }
        else if (c == 1) { for (int i = 0; i < 4; i++) if (bank_open[i]) sd_err("REF with open bank"); }
    }
    uint32_t d = 0xDEADBEEF; bool drv = false;
    for (size_t i = 0; i < rds.size();) { if (rds[i].due == now) { d = rds[i].data; drv = true; rds.erase(rds.begin() + i); } else i++; }
    dq_in = drv ? d : 0xDEADBEEF;
    t->dq_ext = dq_in; t->dq_ext_en = drv;   // 駆動の衝突は検出できない（tb_sdram_vl_v0.5 で RTL の DQ 駆動を検査済み）
}
// ---------------- SD カード（SPI） ----------------
static std::vector<uint8_t> card, rq; static size_t rq_rd = 0;
static int nbits = 0, mst = 0, cb = 0, wi = 0, acmd41 = 0; static size_t waddr = 0;
static uint8_t rxs = 0, obyte = 0xFF, miso_r = 1; static int cmdn = 0; static uint32_t carg = 0; static bool idle_state = true;
static void push(uint8_t b) { rq.push_back(b); }
static void exec_cmd() {
    switch (cmdn) {
    case 0: idle_state = true; push(0xFF); push(0xFF); push(1); break;
    case 8: push(0xFF); push(0xFF); push(1); push(0); push(0); push(1); push(0xAA); break;
    case 55: push(0xFF); push(0xFF); push(idle_state ? 1 : 0); break;
    case 41: push(0xFF); push(0xFF); acmd41++; if (acmd41 < 4) push(1); else { idle_state = false; push(0); } break;
    case 58: push(0xFF); push(0xFF); push(0); push(0xC0); push(0xFF); push(0x80); push(0); break;
    case 17: push(0xFF); push(0xFF); push(0); push(0xFF); push(0xFF); push(0xFE);
             for (int j = 0; j < 512; j++) push((size_t)carg * 512 + j < card.size() ? card[(size_t)carg * 512 + j] : 0); push(0xAA); push(0xBB); break;
    case 24: push(0xFF); push(0xFF); push(0); waddr = (size_t)carg * 512; mst = 2; break;
    default: push(0xFF); push(0xFF); push(4); break;
    }
}
static void rx_byte(uint8_t b) {
    switch (mst) {
    case 0: if ((b >> 6) == 1) { cmdn = b & 63; carg = 0; cb = 0; mst = 1; } break;
    case 1: if (cb < 4) carg = (carg << 8) | b; cb++; if (cb == 5) { mst = 0; exec_cmd(); } break;
    case 2: if (b == 0xFE) { mst = 3; wi = 0; } break;
    case 3: if (waddr + wi < card.size()) card[waddr + wi] = b; wi++; if (wi == 512) { mst = 4; wi = 0; } break;
    case 4: wi++; if (wi == 2) { push(5); for (int i = 0; i < 6; i++) push(0); push(0xFF); mst = 0; } break;
    }
}
static uint8_t sck_p = 0, cs_p = 1;
static void sd_step_pre(uint8_t& mosi_pre) { mosi_pre = t->sd_mosi; }
static void sd_step_post(uint8_t mosi_pre) {
    uint8_t sck = t->sd_clk, cs = t->sd_cs;
    if (!cs && cs_p) { nbits = 0; obyte = 0xFF; miso_r = 1; }
    if (!cs && sck && !sck_p) { rxs = (rxs << 1) | mosi_pre; nbits++; if (nbits == 8) rx_byte(rxs); }
    if (!cs && !sck && sck_p) {
        if (nbits == 8) { nbits = 0; if (rq_rd < rq.size()) obyte = rq[rq_rd++]; else obyte = 0xFF; miso_r = obyte >> 7; }
        else miso_r = (obyte >> (7 - nbits)) & 1;
    }
    if (rq_rd > 65536 && rq_rd == rq.size()) { rq.clear(); rq_rd = 0; }
    sck_p = sck; cs_p = cs; t->sd_miso = cs ? 1 : miso_r;
}
// ---------------- UART ----------------
static const int BITCLK = 468;
static std::vector<uint8_t> txq; static int tx_ph = -1; static long tx_t = 0; static uint16_t tx_sh = 0;
static void kb_step() {
    if (tx_ph < 0) { if (txq.empty()) { t->uart_rx = 1; return; } tx_sh = (uint16_t)(0x200 | (txq.front() << 1)); txq.erase(txq.begin()); tx_ph = 0; tx_t = 0; }
    t->uart_rx = (tx_sh >> tx_ph) & 1;
    if (++tx_t >= BITCLK) { tx_t = 0; if (++tx_ph >= 10) { tx_ph = -1; } }
}
static int rx_st = 0; static long rx_t = 0; static uint8_t rx_b = 0; static int rx_n = 0; static std::string line;
static bool seen_f4fb = false; static double f4fb_at = 0; static bool keys_done = false; static int hang_n = 0; static bool hang_exit = true, hung = false;
static void dbg_line(const std::string& l) {
    double s = now / FCLK;
    printf("[%9.3f] %s\n", s, l.c_str()); fflush(stdout);
    if (!seen_f4fb && l.compare(0, 10, "MF4FB-F504") == 0) { seen_f4fb = true; f4fb_at = s; }
    if (keys_done && l.compare(0, 13, "MF4FB-F504 S:") == 0 && strtol(l.substr(13, 4).c_str(), 0, 16) < 0x8000) { if (++hang_n >= 3) { printf("[%9.3f] HANG\n", s); hung = true; } }
    else hang_n = 0;
}
static void dbg_rx_step() {
    int b = t->uart_tx;
    if (rx_st == 0) { if (!b) { rx_st = 1; rx_t = 0; } return; }
    rx_t++;
    if (rx_st == 1) { if (rx_t == BITCLK / 2) { if (b) rx_st = 0; else { rx_st = 2; rx_t = 0; rx_n = 0; rx_b = 0; } } return; }
    if (rx_t == BITCLK) {
        rx_t = 0;
        if (rx_n < 8) { rx_b |= (uint8_t)(b << rx_n); rx_n++; }
        else { rx_st = 0; if (rx_b == '\n') { if (!line.empty()) dbg_line(line); line.clear(); } else if (rx_b != '\r') line += (char)rx_b; }
    }
}
// ---------------- 照合用ハッシュ ----------------
static FILE* hlog = nullptr; static uint64_t hv = 1469598103934665603ULL; static long tr_from = -1, tr_to = -1;
static void hash_step() {
    uint64_t w[3];
    w[0] = (uint64_t)t->O_sdram_cs_n | (uint64_t)t->O_sdram_ras_n << 1 | (uint64_t)t->O_sdram_cas_n << 2 | (uint64_t)t->O_sdram_wen_n << 3 | (uint64_t)t->O_sdram_cke << 4
         | (uint64_t)t->O_sdram_ba << 5 | (uint64_t)t->O_sdram_dqm << 7 | (uint64_t)t->O_sdram_addr << 11 | (uint64_t)t->sd_clk << 22 | (uint64_t)t->sd_mosi << 23 | (uint64_t)t->sd_cs << 24
         | (uint64_t)t->uart_tx << 25 | (uint64_t)t->rs_tx << 26 | (uint64_t)t->led << 27;
    w[1] = t->dq_pin; w[2] = 0;
    for (int i = 0; i < 2; i++) { hv ^= w[i]; hv *= 1099511628211ULL; }
    if (now >= tr_from && now <= tr_to) printf("TR %ld %011llx %08x ext=%d %08x\n", now, (unsigned long long)w[0], (unsigned)w[1], (int)t->dq_ext_en, (unsigned)t->dq_ext);
    if (hlog && (now & 0xFFFF) == 0xFFFF) { fprintf(hlog, "%ld %016llx\n", now, (unsigned long long)hv); fflush(hlog); }
}

// ---------------- v0.11: OS-9 の測定 ----------------
struct Step { std::string wait, keys; };
static std::vector<Step> steps;
static int st_i = 0, st_ph = 0, st_ci = 0; static long st_next = 0, st_cr = 0, drv_scan = 0, drv_snap = 0, drv_end = 0; static int logstep = -1; static bool logw = false;
#include <map>
#include <algorithm>
static std::map<int,long> phist, iord, iowr; static long pwin = 0;
static long nev = 0, ncv = 0, nsh = 0, last_act = 0, npk = 0; static bool seen_dh = false;
static std::string scr_text(VTOP* tt) {
    std::string r(2048, ' '); auto* ro = tt->rootp;
    for (int i = 0; i < 2048; i++) { int c = ro->sim_top__DOT__u__DOT__core__DOT__sub__DOT__cvc[i]; r[i] = (c >= 0x20 && c < 0x7f) ? (char)c : ' '; }
    return r;
}
static bool prompt_alone(const std::string& s) {   // 最後の "OS9:" の後ろ 8 文字が空白
    size_t p = s.rfind("OS9:"); if (p == std::string::npos || p + 12 > s.size()) return false;
    for (int k = 4; k < 12; k++) if (s[p + k] != ' ') return false;
    return true;
}
static void ev(const char* what, long a, long b, long c) { printf("[EV %12ld %9.4f] %s %02lx %02lx %04lx\n", now, now / FCLK, what, a, b, c); }
static void drv_step() {
    auto* r = t->rootp;
    static int p_fd01 = 0, p_fd05 = 0, p_shr = 0, p_cv = 0;
    int pc = r->sim_top__DOT__u__DOT__core__DOT__cpu_pc;
    int fd01 = r->sim_top__DOT__u__DOT__core__DOT__cpu_re_io && r->sim_top__DOT__u__DOT__core__DOT__io_a == 1;
    int fd05 = r->sim_top__DOT__u__DOT__core__DOT__cpu_we_io && r->sim_top__DOT__u__DOT__core__DOT__io_a == 5;
    int shr = r->sim_top__DOT__u__DOT__core__DOT__shr_we, cv = r->sim_top__DOT__u__DOT__core__DOT__sub__DOT__cvc_we;
    if (logw) {
        if (fd01 && !p_fd01) ev("FD01rd", r->sim_top__DOT__u__DOT__core__DOT__kd00, r->sim_top__DOT__u__DOT__core__DOT__kd01, pc);
        if (fd05 && !p_fd05) ev("FD05wr", r->sim_top__DOT__u__DOT__core__DOT__io_d, 0, pc);
        if (shr && !p_shr && nsh++ < 4000) ev("SHRwr ", r->sim_top__DOT__u__DOT__core__DOT__addr & 0x7f, r->sim_top__DOT__u__DOT__core__DOT__dout, pc);
        if (cv && !p_cv) { if (ncv++ < 3000) ev("CVCwr ", r->sim_top__DOT__u__DOT__core__DOT__sub__DOT__cv_wa & 0xff, r->sim_top__DOT__u__DOT__core__DOT__sub__DOT__cv_wd, r->sim_top__DOT__u__DOT__core__DOT__sub__DOT__cv_wa >> 8); }
    }
    if ((shr && !p_shr) || (cv && !p_cv)) last_act = now;
    if (logw && seen_dh) { static int p_re = 0, p_we = 0; int re = r->sim_top__DOT__u__DOT__core__DOT__cpu_re_io, we = r->sim_top__DOT__u__DOT__core__DOT__cpu_we_io, ia = r->sim_top__DOT__u__DOT__core__DOT__io_a;
        phist[pc]++; pwin++; if (re && !p_re) iord[ia]++; if (we && !p_we) iowr[ia]++; p_re = re; p_we = we; }
    p_fd01 = fd01; p_fd05 = fd05; p_shr = shr; p_cv = cv;
    if (now < drv_scan) return;
    drv_scan = now + 54000;   // 1 ms ごとに画面を見る
    std::string s = scr_text(t);
    if (getenv("SNAP") ? now >= drv_snap : now >= drv_snap) { drv_snap = now + (long)((getenv("SNAP") ? atof(getenv("SNAP")) : 5.0) * FCLK);
        printf("[SCR %9.3f] step=%d ph=%d\n", now / FCLK, st_i, st_ph);
        for (int rw = 0; rw < 25; rw++) { std::string l = s.substr(rw * 80, 80); size_t e = l.find_last_not_of(' '); if (e != std::string::npos) printf("  |%s\n", l.substr(0, e + 1).c_str()); } fflush(stdout); }
    if (logw && !seen_dh && s.find("Dhrystone") != std::string::npos) { seen_dh = true; printf("[EV %12ld %9.4f] SCREEN 'Dhrystone' appeared\n", now, now / FCLK); }
    if (st_i >= (int)steps.size()) { if (drv_end && now >= drv_end) { printf("[EV %12ld %9.4f] DONE\n", now, now / FCLK); hung = true; hang_exit = true; } return; }
    Step& sp = steps[st_i];
    if (st_ph == 0) {   // 待ち
        bool ok = (sp.wait.empty() || sp.wait == "PROMPT") ? prompt_alone(s) : (s.find(sp.wait) != std::string::npos);
        if (ok && now >= st_next) { st_ph = 1; st_ci = 0; st_next = now + (long)(0.3 * FCLK); if (st_i == logstep) { logw = true; seen_dh = false; printf("[EV %12ld %9.4f] LOG START step %d\n", now, now / FCLK, st_i); } printf("[%9.3f] STEP %d typing '%s'\n", now / FCLK, st_i, sp.keys.c_str()); }
    } else if (st_ph == 1 && now >= st_next) {   // 入力
        if (st_ci < (int)sp.keys.size()) { txq.push_back((uint8_t)sp.keys[st_ci++]); st_next = now + (long)(0.05 * FCLK); }
        else { txq.push_back(0x0d); st_cr = now; printf("[EV %12ld %9.4f] CR queued (step %d)\n", now, now / FCLK, st_i); st_ph = 2; st_next = now + (long)(0.2 * FCLK); }
    } else if (st_ph == 2 && now >= st_next) {   // 実行中: 新しいプロンプトを待つ
        if (!getenv("NOPK") && !prompt_alone(s) && now - last_act > (long)(1.5 * FCLK) && now - st_cr > (long)(1.5 * FCLK)) { txq.push_back(0x0d); last_act = now; npk++; printf("[EV %12ld %9.4f] PAGEKEY %ld\n", now, now / FCLK, npk); }
        if (prompt_alone(s)) { printf("[EV %12ld %9.4f] PROMPT back (step %d), %ld clk after CR queued\n", now, now / FCLK, st_i, now - st_cr);
            if (st_i == logstep) { logw = false; printf("[EV] counts: shr=%ld cvc=%ld\n", nsh, ncv);
                printf("[PC] window %ld clk\n", pwin); std::map<int,long> bins; for (auto& kv : phist) bins[kv.first >> 8] += kv.second;
                std::vector<std::pair<long,int>> v; for (auto& kv : bins) v.push_back({kv.second, kv.first}); std::sort(v.rbegin(), v.rend());
                for (size_t i = 0; i < v.size() && i < 24; i++) printf("[PCBIN] %02x00-%02xFF %10ld %6.2f%%\n", v[i].second, v[i].second, v[i].first, 100.0 * v[i].first / pwin);
                v.clear(); for (auto& kv : phist) v.push_back({kv.second, kv.first}); std::sort(v.rbegin(), v.rend());
                for (size_t i = 0; i < v.size() && i < 40; i++) printf("[PC] %04x %10ld %6.2f%%\n", v[i].second, v[i].first, 100.0 * v[i].first / pwin);
                v.clear(); for (auto& kv : iord) v.push_back({kv.second, kv.first}); std::sort(v.rbegin(), v.rend()); for (size_t i = 0; i < v.size() && i < 12; i++) printf("[IOR] FD%02x %8ld\n", v[i].second, v[i].first);
                v.clear(); for (auto& kv : iowr) v.push_back({kv.second, kv.first}); std::sort(v.rbegin(), v.rend()); for (size_t i = 0; i < v.size() && i < 12; i++) printf("[IOW] FD%02x %8ld\n", v[i].second, v[i].first); } st_i++; st_ph = 0; st_next = now + (long)(0.5 * FCLK); if (st_i >= (int)steps.size()) drv_end = now + (long)(1.0 * FCLK); }
    }
}
// ---------------- メイン ----------------
static long U = 0; static int PH = 0;   // 時間の単位（1/756 MHz）と pclk の位相（0〜29 単位）
static bool step_unit() {   // 1 単位進める。sys54 の立ち上がりを処理したら true
    int us = (int)(U % 14), up = (int)(((U - PH) % 30 + 30) % 30);
    bool sr = us == 0, sf = us == 7, pr = up == 0, pf = up == 15;
    U++;
    if (!(sr || sf || pr || pf)) return false;
    uint8_t mosi_pre = 0;
    if (sr) { sd_step_pre(mosi_pre); sdram_step(); kb_step(); t->sys_clk = 1; }
    if (sf) t->sys_clk = 0;
    if (pr) t->pclk_ext = 1;
    if (pf) t->pclk_ext = 0;
    t->eval();
    if (sr) { sd_step_post(mosi_pre); dbg_rx_step(); hash_step(); now++; }
    return sr;
}
int main(int argc, char** argv) {
    Verilated::commandArgs(argc, argv);
    std::string imgf;
    for (int i = 1; i < argc; i++) if (!strncmp(argv[i], "+IMG=", 5)) imgf = argv[i] + 5;
    FILE* f = fopen(imgf.c_str(), "rb"); if (!f) { puts("IMG open error"); return 2; }
    fseek(f, 0, SEEK_END); long isz = ftell(f); fseek(f, 0, SEEK_SET); card.assign(isz, 0); if (fread(card.data(), 1, isz, f) != (size_t)isz) puts("IMG short read"); fclose(f);
    const double TMAX = getenv("TMAX") ? atof(getenv("TMAX")) : 70.0;
    std::string keyat = getenv("KEYAT") ? getenv("KEYAT") : "1:0d,7:0d,13:0d";
    struct K { double at; uint8_t b; bool sent; }; std::vector<K> keys;
    for (size_t p = 0; p < keyat.size();) { size_t q = keyat.find(',', p); std::string e = keyat.substr(p, q == std::string::npos ? std::string::npos : q - p);
        size_t c = e.find(':'); if (c != std::string::npos) keys.push_back({atof(e.substr(0, c).c_str()), (uint8_t)strtol(e.substr(c + 1).c_str(), 0, 16), false});
        if (q == std::string::npos) break; p = q + 1; }
    if (getenv("HASHLOG")) hlog = fopen(getenv("HASHLOG"), "w");
    if (getenv("TRACE")) sscanf(getenv("TRACE"), "%ld:%ld", &tr_from, &tr_to);
    PH = getenv("PHASE") ? atoi(getenv("PHASE")) % 30 : 0; if (getenv("HANGEXIT")) hang_exit = atoi(getenv("HANGEXIT")) != 0;
    printf("PHASE %d（pclk の立ち上がり = sys54 の立ち上がりから %.3f ns 後）\n", PH, PH * 1000.0 / 756.0);
    t = new VTOP;
    t->sys_clk = 0; t->pclk_ext = 0; t->s1 = 0; t->s2 = 0; t->hdmi_hpd = 0; t->sd_miso = 1; t->uart_rx = 1; t->rs_rx = 1; t->dq_ext = 0; t->dq_ext_en = 0;
    t->eval();
    if (getenv("KEYABS")) { seen_f4fb = true; f4fb_at = 0; }   // v0.4: キー注入の時刻を F4FB でなく、開始からの秒にする（OS-9 の起動試験用）
    const long nmax = (long)(TMAX * FCLK);
    bool b5tr = getenv("B5") != 0;
    long zw[8] = {0}; long zwait = 0, zgr = 0, mgr = 0, zsw = 0; int zq_q = 0, mk_q = 0;   // v0.10: [ZA] の計数
    bool zcnt = getenv("ZCNT") != 0; long zT = 0, zC = 0, zS = 0, zA = 0, zM1 = 0; int zs_q = 0, m1_q = 1; long znext = (long)(0.1 * FCLK);
    int CCPL = getenv("CCPC") ? (int)strtol(getenv("CCPC"), 0, 16) : 0, CCPH = getenv("CCPC") && strchr(getenv("CCPC"), ':') ? (int)strtol(strchr(getenv("CCPC"), ':') + 1, 0, 16) : 0xFFFF;   // v0.7: PC の範囲で絞る（CCPC="F040:F04B"）
    bool cctr = getenv("CCA") != 0; double CCA = getenv("CCA") ? atof(getenv("CCA")) : 0, CCB = getenv("CCB") ? atof(getenv("CCB")) : 0;
    bool drv = getenv("DRV") != 0;
    if (drv) { std::string sv = getenv("STEPS") ? getenv("STEPS") : "";
        for (size_t p = 0; p <= sv.size();) { size_t q = sv.find('|', p); if (q == std::string::npos) q = sv.size(); std::string e = sv.substr(p, q - p); size_t c = e.find('=');
            steps.push_back({c == std::string::npos ? "" : e.substr(0, c), c == std::string::npos ? e : e.substr(c + 1)}); p = q + 1; }
        logstep = getenv("LOGSTEP") ? atoi(getenv("LOGSTEP")) : (int)steps.size() - 1; }
    while (now < nmax && !(hung && hang_exit)) {
        if (!step_unit()) continue;
        if (drv) drv_step();
        if (zcnt) { auto* r = t->rootp; int cr = r->sim_top__DOT__u__DOT__core__DOT__z80bd__DOT__cen_raw, zs = r->sim_top__DOT__u__DOT__core__DOT__z80bd__DOT__zstall;
            int m1a = (!r->sim_top__DOT__u__DOT__core__DOT__z80bd__DOT__m1_n && !r->sim_top__DOT__u__DOT__core__DOT__z80bd__DOT__mreq_n) ? 0 : 1;   // M1 サイクル（0 = M1 中）
            if (!r->sim_top__DOT__u__DOT__core__DOT__z80bd__DOT__z_rst_n) cr = 0;   // Z80 がリセット中は数えない
            { auto* c = r; int zq = c->sim_top__DOT__u__DOT__core__DOT__z_mreq, zk = c->sim_top__DOT__u__DOT__core__DOT__z_mack;   // v0.10
              int ast = c->sim_top__DOT__u__DOT__core__DOT__sdp__DOT__ast, who = c->sim_top__DOT__u__DOT__core__DOT__sdp__DOT__who, mk = c->sim_top__DOT__u__DOT__core__DOT__mem_ack;
              if (zq && !zk) { zwait++; int k = (ast == 1) ? (who == 0 ? 0 : who == 1 ? 1 : who == 3 ? 2 : who == 4 ? 3 : who == 5 ? 4 : 7) : (ast == 2 ? 5 : 6); zw[k]++; }
              if (zq && !zq_q) zgr++; if (mk && !mk_q) mgr++; zq_q = zq; mk_q = mk;
              if (zs && c->sim_top__DOT__u__DOT__core__DOT__z80bd__DOT__own_w) zsw++; }
            if (cr) { zC++; if (!zs) zT++; } if (zs) zS++; if (zs && !zs_q) zA++; if (!m1a && m1_q) zM1++; zs_q = zs; m1_q = m1a;
            if (now >= znext) { if (zA) printf("[Z %7.2f] T=%ld cen=%ld stall=%ld acc=%ld m1=%ld eff=%.4f MHz\n", now / FCLK, zT, zC, zS, zA, zM1, zT / 0.1 / 1e6); znext += (long)(0.1 * FCLK);
                if (zgr) printf("[ZA %7.2f] zreq=%ld wait=%ld (%.2f/req) main=%ld rom=%ld g=%ld v=%ld self=%ld gap=%ld idle=%ld other=%ld mack=%ld stall_win=%ld\n", now / FCLK, zgr, zwait, (double)zwait / zgr,
                    zw[0], zw[1], zw[2], zw[3], zw[4], zw[5], zw[6], zw[7], mgr, zsw);
                for (auto& x : zw) x = 0; zwait = zgr = mgr = zsw = 0;
                zT = zC = zS = zA = zM1 = 0; } }
        if (b5tr) { auto* r = t->rootp; int v = (r->sim_top__DOT__u__DOT__core__DOT__mdc_irq << 10) | (r->sim_top__DOT__u__DOT__core__DOT__fdc_irq6 << 9) | (((r->sim_top__DOT__u__DOT__core__DOT__r2c >> 3) & 1) << 8) | r->sim_top__DOT__u__DOT__core__DOT__fdc__DOT__cmd;   // v0.8: FD03 bit5 の源
            static int lastv = -1; static int nb5 = 0;
            int k5 = ((((v >> 9) & (v >> 8)) | (v >> 10)) & 1) | (((v >> 8) & 1) << 1) | (((v >> 10) & 1) << 2);   // bit5 の値、r2c3、mdc_irq の変化だけで出す（FDC の毎セクタの IRQ では出さない）
            static int lastk = -1;
            if (k5 != lastk && nb5 < 2000) { lastk = k5; { printf("[B5 %9.4f] mdc_irq=%d fdc_irq=%d r2c3=%d fdc_cmd=%02x pc=%04x\n", now / FCLK, (v >> 10) & 1, (v >> 9) & 1, (v >> 8) & 1, v & 0xFF, r->sim_top__DOT__u__DOT__core__DOT__cpu_pc); lastv = v; nb5++; } (void)lastv; } }
        if (cctr) { double s = now / FCLK;   // v0.5: 窓 [CCA, CCB] 秒の間、CC・FD03・PC を、CC の変化と 0.25 秒ごとに出す
            if (s >= CCA && s <= CCB) { auto* r = t->rootp; int cc = r->sim_top__DOT__u__DOT__core__DOT__o_cc, f3 = r->sim_top__DOT__u__DOT__core__DOT__fd03, pc = r->sim_top__DOT__u__DOT__core__DOT__cpu_pc;
                static int lastcc = -1, lastf3 = -1; static double lasts = -1; static int nline = 0;
                if ((pc >= CCPL && pc <= CCPH) && ((cc & 0x50) != (lastcc & 0x50) || (f3 & 1) != lastf3 || s - lasts >= 0.25) && nline < 4000) { printf("[CC %9.4f] pc=%04x cc=%02x fd03=%02x\n", s, pc, cc, f3); lastcc = cc; lastf3 = f3 & 1; lasts = s; nline++; } } }
        if (seen_f4fb && !keys_done) { double s = now / FCLK; bool all = true;
            for (auto& k : keys) { if (!k.sent && s >= f4fb_at + k.at) { k.sent = true; txq.push_back(k.b); printf("[%9.3f] KEY %02X\n", s, k.b); } all = all && k.sent; }
            if (all) keys_done = true; }
    }
    if (getenv("DUMP")) {   // v0.6: 終了時に SDRAM モデルの範囲をファイルへ。DUMP="<開始バイト番地 16 進>:<長さ>:<ファイル>,..."（先頭 1MB = メイン RAM、0x200000- = Z80 の 64KB）
        std::string d = getenv("DUMP");
        for (size_t p = 0; p < d.size();) { size_t q = d.find(',', p); std::string e = d.substr(p, q == std::string::npos ? std::string::npos : q - p);
            unsigned long ad = strtoul(e.c_str(), 0, 16); size_t c1 = e.find(':'), c2 = e.find(':', c1 + 1); unsigned long ln = strtoul(e.substr(c1 + 1, c2 - c1 - 1).c_str(), 0, 0);
            std::string fn = e.substr(c2 + 1); FILE* f = fopen(fn.c_str(), "wb");
            if (f) { for (unsigned long i = 0; i < ln; i++) { unsigned long b = ad + i; fputc((mem[b >> 2] >> (8 * (b & 3))) & 0xFF, f); } fclose(f); printf("DUMP %s: %lx +%lu\n", fn.c_str(), ad, ln); }
            if (q == std::string::npos) break; p = q + 1; }
    }
    printf("end t=%.3f s, SDRAM model errors %ld\n", now / FCLK, sd_errs);
    delete t; return 0;
}
