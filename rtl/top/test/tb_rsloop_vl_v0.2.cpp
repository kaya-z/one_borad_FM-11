// tb_rsloop_vl_v0.2.cpp  版: 0.2（v0.1 から: 環境変数 NB = 受け取るバイト数（既定 3）。作成: 2026-12-13）
// tb_rsloop_vl_v0.1.cpp  版: 0.1  作成: 2026-12-13  ライセンス: MIT（tb_boot_vl_v0.14.cpp の前半を流用）
// RS-232C ch0 のループバック（rs_rxd = rs_txd）を、実 CPU（mc6809u）が実行する小さなプログラムで確かめる。
// プログラム（rsloop_v0.1.asm）は 8251 を初期化して A3 を送り、受信後の状態（$FD07）とデータ（$FD06）を、同じ TX から送り返す。
// このテストが、tx 側のバイトを復号して表示する: 1 バイト目 = A3（ループバックで受信した本人）、2 バイト目 = 状態、3 バイト目 = データ。
// tb_boot_vl_v0.13.cpp 版0.13（v0.12 から: IOLOG 時にブロック要求 b_req/b_done/b_err をログ）
// v0.13: POST 区間にも SD カード・モデルの SPI 処理を追加（以前は POST 中 miso が固定され、2 回目以降のブロック読みが必ずエラーになっていた = 試験環境の不具合）
// tb_boot_vl_v0.14.cpp 版0.14（v0.13 から: 環境変数 DIP（既定 0xBF）と HD=<ファイル>（HD0 を SD モデルの LBA 3000 に置く）を追加）
// tb_boot_vl_v0.11.cpp 版0.11（v0.10 から: 環境変数 IOLOG=1 で POST 中のメイン I/O アクセス（FDC $18-$1F、DMAC $30-$3F、$03-$05）をログ。$057F 到達で停止）
// （2026-12-06 追記: SDRAM モデルを BL=1・逆相クロック取り込み 3 クロックに変更。sdram_ctrl v0.4 用）
// tb_boot_vl_v0.8.cpp 版0.8: v0.7 から SDRAM モデルを BL=8 読み（MRS 0x223）に変更（sdram_ctrl v0.3 用）
// tb_boot_vl_v0.7.cpp 版0.7: v0.6 から PASS 判定を映像取り込み前の PC で行う（取り込み中に CPU が進み誤 FAIL となった不具合の修正）
// tb_boot_vl_v0.6.cpp  版: 0.6（v0.5 から: pclk 生成、ANK ROM 読み込み +ANK=、ブート後に映像 1 フレームを TMDS 復号して PNG 出力 +PNG=）/ 旧 0.5（v0.4 から: 環境変数 DUMPMEM=1 で $0010-$001F を表示）/ 旧 0.4（v0.3 から: SDRAM コマンド模型でトップ v0.9 の SDRAM ピンを検査・メモリ供給）/ 旧 0.3（v0.2 から: サブ ROM を SDRAM 模型（遅延 SRQ_LAT クロック）に置き換え）/ 旧 0.2（v0.1 から: サブ ROM の読み込み +SUBE= +SUB=、サブの状態表示、PCLOG2 = サブ PC のページ初通過ログ）
// tb_boot_vl_v0.1.cpp  版: 0.1  作成: 2026-12-06  ライセンス: MIT
// ブート試験の Verilator 版（tb_boot_v0.1.v と同じ内容）。fm11_main_top + 1 MB メモリ・モデル + SDHC カード・モデル。
// 実行: rtl/subcpu で（ucode hex を相対パスで読むため）  ./Vfm11_main_top +ROM=boot6809.rom +FD=fb2hd00.img
#include "Vfm11_main_top.h"
#include "Vfm11_main_top___024root.h"
#include "verilated.h"
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <vector>
#include <string>
#include <zlib.h>
static Vfm11_main_top* t;
static std::vector<uint8_t> card(28 << 20, 0xEE), rq;
static const int CL = 2, T_RCD = 2, T_RP = 2, T_RFC = 5;
static std::vector<uint32_t> mem(1 << 21);          // 2M x 32
static long now = 0; static int errs = 0;
// モデルの状態
static int init_st = 0;                              // 0: 未、1: PRE 済み、2: REF1、3: REF2、4: MRS 済み
static long last_ref = -1, last_cmd_ref = -1, last_pre_all = -1, last_mrs = -1;
static long act_t[4] = {-1000, -1000, -1000, -1000}; static bool bank_open[4]; static long bank_close[4] = {-1000, -1000, -1000, -1000};
static int act_row[4]; static long max_ref_gap = 0; static long ref_cnt = 0;
struct Rd { long due; uint32_t data; }; static std::vector<Rd> rds;
static void err(const char* m) { if (errs < 20) printf("MODEL ERROR @%ld: %s\n", now, m); errs++; }
static uint32_t dq_next = 0;
static void model_step() {
    if (!t->rst_n) return;
    int cs = t->sd_cs_n, ras = t->sd_ras_n, cas = t->sd_cas_n, we = t->sd_we_n;
    int ba = t->sd_ba, a = t->sd_a;
    if (!cs) {
        int c = (ras << 2) | (cas << 1) | we;           // NOP=7 ACT=3 RD=5 WR=4 PRE=2 REF=1 MRS=0
        if (c == 3) {                                    // ACT
            if (init_st < 4) err("ACT before init done");
            if (now - bank_close[ba] < 0) err("ACT too early after AP");
            if (bank_open[ba]) err("ACT to open bank");
            if (now - act_t[ba] < 4) err("tRC");
            act_t[ba] = now; bank_open[ba] = true; act_row[ba] = a;
        } else if (c == 5 || c == 4) {                  // RD / WR
            if (!bank_open[ba]) err("RD/WR to closed bank");
            if (now - act_t[ba] < T_RCD) err("tRCD");
            int col = a & 0xFF; bool ap = (a >> 10) & 1;
            uint32_t idx = ((uint32_t)ba << 19) | ((uint32_t)act_row[ba] << 8) | col;
            if (c == 5) { rds.push_back({now + CL, mem[idx]}); if (ap) bank_close[ba] = now + 1 + T_RP - 1 + 1; }   // BL=1。SDRAM クロック逆相の構成: 登録の 3 クロック後に取り込む
            else {
                uint32_t d = t->sd_dq_o, m = mem[idx];
                if (!t->sd_dq_oe) err("WR without dq_oe");
                for (int i = 0; i < 4; i++) if (!((t->sd_dqm >> i) & 1)) m = (m & ~(0xFFu << (8 * i))) | (d & (0xFFu << (8 * i)));
                mem[idx] = m; bank_close[ba] = now + 1 + 2 + T_RP;   // データ 1 + tWR 2 + tRP
            }
            if (ap) bank_open[ba] = false;
        } else if (c == 2) {                              // PRE
            if (a & 0x400) { last_pre_all = now; if (init_st == 0) init_st = 1; for (int i = 0; i < 4; i++) bank_open[i] = false; }
        } else if (c == 1) {                              // REF
            for (int i = 0; i < 4; i++) if (bank_open[i]) err("REF with open bank");
            if (init_st == 1) init_st = 2; else if (init_st == 2) init_st = 3;
            if (last_cmd_ref >= 0 && now - last_cmd_ref < T_RFC) err("tRFC");
            if (init_st >= 4 && last_ref >= 0) { long g = now - last_ref; if (g > max_ref_gap) max_ref_gap = g; }
            last_ref = now; last_cmd_ref = now; ref_cnt++;
        } else if (c == 0) {                              // MRS
            if (init_st != 3) err("MRS out of order");
            if (a != 0x20) err("mode register value");
            init_st = 4; last_mrs = now;
        }
    }
    // 読み出しデータ: 期日のクロックの後に有効
    dq_next = 0xDEADBEEF;
    for (size_t i = 0; i < rds.size();) { if (rds[i].due == now) { dq_next = rds[i].data; rds.erase(rds.begin() + i); } else i++; }
    t->sd_dq_i = dq_next;
}
static inline uint32_t sidx(uint32_t ad) { return (((ad >> 21) & 3) << 19) | (((ad >> 10) & 0x7FF) << 8) | ((ad >> 2) & 0xFF); }
static inline void wr_b(uint32_t ad, uint8_t d) { uint32_t& w = mem[sidx(ad)]; int s = 8 * (ad & 3); w = (w & ~(0xFFu << s)) | ((uint32_t)d << s); }
static inline uint8_t rd_b(uint32_t ad) { return (mem[sidx(ad)] >> (8 * (ad & 3))) & 0xFF; }
static double pacc = 0; static int tmds_prev_de = 0; static std::vector<uint32_t> vfb(640 * 480, 0); static int vx = 0, vy = 0, vframes = 0; static bool vcap = false; static long tmds_bad = 0;
static int dvi_dec(int q) { int d = (q & 0x200) ? (~q & 0xFF) : (q & 0xFF); int o = d & 1; int prev = d & 1;
    for (int i = 1; i < 8; i++) { int bi = (d >> i) & 1; int x = (q & 0x100) ? (bi ^ prev) : (1 - (bi ^ prev)); o |= x << i; prev = bi; } return o; }
static void pclk_edge() {
    int de_before = t->vid_de; t->pclk = 1; t->eval(); t->pclk = 0; t->eval();
    if (t->vid_frame) { vframes++; vx = vy = 0; }
    if (vcap && vframes == 3 && tmds_prev_de) { if (vx < 640 && vy < 480) vfb[vy * 640 + vx] = (dvi_dec(t->tmds_r) << 16) | (dvi_dec(t->tmds_g) << 8) | dvi_dec(t->tmds_b); vx++; }
    if (vcap && tmds_prev_de && !de_before) {}
    if (tmds_prev_de && !t->vid_de) { vx = 0; vy++; }
    tmds_prev_de = de_before; (void)tmds_bad;
}
static void tick_hi() { model_step(); t->clk = 1; t->eval(); now++; pacc += 25.2 / 54.0; while (pacc >= 1.0) { pacc -= 1.0; pclk_edge(); } }
static void write_png(const char* path, const std::vector<uint32_t>& fb) {
    int w = 640, h = 480; std::vector<uint8_t> raw; for (int y = 0; y < h; y++) { raw.push_back(0); for (int x = 0; x < w; x++) { uint32_t v = fb[y * w + x]; raw.push_back(v >> 16); raw.push_back(v >> 8); raw.push_back(v); } }
    uLongf cl = compressBound(raw.size()); std::vector<uint8_t> comp(cl); compress(comp.data(), &cl, raw.data(), raw.size());
    FILE* f = fopen(path, "wb"); auto be = [&](uint32_t v) { uint8_t b[4] = {(uint8_t)(v >> 24), (uint8_t)(v >> 16), (uint8_t)(v >> 8), (uint8_t)v}; fwrite(b, 1, 4, f); };
    auto chunk = [&](const char* ty, const uint8_t* d, uint32_t n) { be(n); fwrite(ty, 1, 4, f); if (n) fwrite(d, 1, n, f); uLong c = crc32(0, (const Bytef*)ty, 4); if (n) c = crc32(c, d, n); be(c); };
    fwrite("\x89PNG\r\n\x1a\n", 1, 8, f); uint8_t ihh[13] = {0, 0, (uint8_t)(w >> 8), (uint8_t)w, 0, 0, (uint8_t)(h >> 8), (uint8_t)h, 8, 2, 0, 0, 0};
    chunk("IHDR", ihh, 13); chunk("IDAT", comp.data(), cl); chunk("IEND", nullptr, 0); fclose(f);
}
static void tick_hi_dummy() {}
static void tick_lo() { t->clk = 0; t->eval(); }
// ---- SD カード・モデル ----
static int nbits = 0, mst = 0, cb = 0, waddr = 0, wi = 0, acmd41 = 0; static size_t rq_rd = 0;
static uint8_t rxs = 0, obyte = 0xFF, miso_r = 1; static int cmdn = 0; static uint32_t carg = 0; static bool idle_state = true;
static void push(uint8_t b) { rq.push_back(b); }
static long rq_rd_dbg_unused;
static void exec_cmd() { if (getenv("SPILOG")) printf("SPICMD %d arg=%u rq_left=%zu\n", cmdn, carg, rq.size());
    switch (cmdn) {
    case 0: idle_state = true; push(0xFF); push(0xFF); push(1); break;
    case 8: push(0xFF); push(0xFF); push(1); push(0); push(0); push(1); push(0xAA); break;
    case 55: push(0xFF); push(0xFF); push(idle_state ? 1 : 0); break;
    case 41: push(0xFF); push(0xFF); acmd41++; if (acmd41 < 4) push(1); else { idle_state = false; push(0); } break;
    case 58: push(0xFF); push(0xFF); push(0); push(0xC0); push(0xFF); push(0x80); push(0); break;
    case 17: push(0xFF); push(0xFF); push(0); push(0xFF); push(0xFF); push(0xFE);
             for (int j = 0; j < 512; j++) push(card[(size_t)carg * 512 + j]); push(0xAA); push(0xBB); break;
    case 24: push(0xFF); push(0xFF); push(0); waddr = carg * 512; mst = 2; break;
    default: push(0xFF); push(0xFF); push(4); break;
    }
}
static void rx_byte(uint8_t b) {
    switch (mst) {
    case 0: if ((b >> 6) == 1) { cmdn = b & 63; carg = 0; cb = 0; mst = 1; } break;
    case 1: if (cb < 4) carg = (carg << 8) | b; cb++; if (cb == 5) { mst = 0; exec_cmd(); } break;
    case 2: if (b == 0xFE) { mst = 3; wi = 0; } break;
    case 3: card[waddr + wi] = b; wi++; if (wi == 512) { mst = 4; wi = 0; } break;
    case 4: wi++; if (wi == 2) { push(5); for (int i = 0; i < 6; i++) push(0); push(0xFF); mst = 0; } break;
    }
}
static void ldw(int a, int d) {
    t->ld_sel = 1; t->ld_we = 1; t->ld_addr = a; t->ld_din = d; tick_hi(); tick_lo(); tick_hi(); tick_lo(); t->ld_sel = 0; t->ld_we = 0; tick_hi(); tick_lo();
}
int main(int argc, char** argv) {
    Verilated::commandArgs(argc, argv);
    std::string romf = "rsloop.rom";
    for (int i = 1; i < argc; i++) if (!strncmp(argv[i], "+ROM=", 5)) romf = argv[i] + 5;
    for (auto& x : mem) x = 0;
    t = new Vfm11_main_top;
    FILE* f = fopen(romf.c_str(), "rb"); if (!f) { puts("ROM open error"); return 2; }
    uint8_t rom[4096] = {0}; fread(rom, 1, 4096, f); fclose(f);
    for (int i = 0; i < 4096; i++) t->rootp->fm11_main_top__DOT__bootrom[i] = rom[i];
    t->rst_n = 0; t->dip = 0xBF; t->kbd_rx = 1; t->rs_rxd = 1; t->miso = 1; t->ld_sel = 0; t->ld_we = 0; t->ld_addr = 0; t->ld_din = 0;
    for (int i = 0; i < 10; i++) { tick_hi(); tick_lo(); }
    t->rst_n = 1;
    const int BIT = 5625;                  // RS_DIV + 1（1 ビットのクロック数）
    long tt = 0; const long TMAX = getenv("TMAX") ? atol(getenv("TMAX")) : 60000000;
    int prev = 1, st = 0, cnt = 0, nb = 0, got[32], ng = 0; const int NBY = getenv("NB") ? atoi(getenv("NB")) : 3; long ctr = 0; int sh = 0;
    while (tt < TMAX && ng < NBY && ng < 32) {
        tick_hi(); tick_lo(); tt++;
        t->rs_rxd = t->rs_txd;             // ループバック
        int tx = t->rs_txd;
        if (st == 0) { if (prev == 1 && tx == 0) { st = 1; ctr = BIT + BIT / 2; nb = 0; sh = 0; } }
        else { if (--ctr == 0) { ctr = BIT; if (nb < 8) { sh |= tx << nb; nb++; } else { got[ng++] = sh; printf("tx byte %d = %02X (t=%ld)\n", ng, sh, tt); st = 0; } } }
        prev = tx;
    }
    printf("main PC = %04x\n", t->cpu_pc);
    if (ng < 3) { puts("RSLOOP FAIL (bytes missing)"); return 1; }
    if (NBY != 3) { delete t; return 0; }   // v0.2: NB 指定時はバイト列の表示だけ
    printf("loopback byte = %02X (A3 expected)\nstatus read before data = %02X\ndata read = %02X\n", got[0], got[1], got[2]);
    puts((got[0] == 0xA3 && got[2] == 0xA3) ? "RSLOOP DATA PASS" : "RSLOOP FAIL");
    printf("status bit1 (RxRDY) = %d  (1 expected when the CPU itself reads the status first)\n", (got[1] >> 1) & 1);
    delete t; return 0;
}
