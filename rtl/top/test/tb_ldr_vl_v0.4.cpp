// tb_ldr_vl_v0.4.cpp  版: 0.4（v0.3 から: fdc_fast_eff（FM11.CFG の FDC_FAST）を +EXPFAST= と照合。作成: 2026-12-13）
// tb_ldr_vl_v0.1.cpp  版: 0.1  作成: 2026-12-06  ライセンス: MIT
// ローダ・モード結合試験: SD カード・イメージ（FAT32、ROM + FD0.IMG）だけを与え、メイン CPU がローダ ROM を走らせて ROM を窓へ流し込み、完了後に FM-11 としてブートして $0400 に到達するまで。
// tb_boot_vl_v0.8 の SDRAM/SD モデルを流用。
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
static std::vector<uint8_t> card(4 << 20, 0xEE), rq;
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
static void exec_cmd() {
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
    std::string fdf = "fb2hd00.img", imgf = "sd.img", ankf, pngf, bootf, subef, subf;
    for (int i = 1; i < argc; i++) { if (!strncmp(argv[i], "+FD=", 4)) fdf = argv[i] + 4; if (!strncmp(argv[i], "+IMG=", 5)) imgf = argv[i] + 5; if (!strncmp(argv[i], "+PNG=", 5)) pngf = argv[i] + 5;
        if (!strncmp(argv[i], "+BOOT=", 6)) bootf = argv[i] + 6; if (!strncmp(argv[i], "+SUBE=", 6)) subef = argv[i] + 6; if (!strncmp(argv[i], "+SUB=", 5)) subf = argv[i] + 5; }
    for (auto& x : mem) x = 0;
    t = new Vfm11_main_top;
    FILE* f = fopen(imgf.c_str(), "rb"); if (!f) { puts("IMG open error"); return 2; } fseek(f, 0, SEEK_END); long isz = ftell(f); fseek(f, 0, SEEK_SET); card.assign(isz, 0xEE); if (fread(card.data(), 1, isz, f) != (size_t)isz) puts("IMG short read"); fclose(f);
    static uint8_t img[1021696]; f = fopen(fdf.c_str(), "rb"); if (!f) { puts("FD open error"); return 2; } fread(img, 1, sizeof img, f); fclose(f);
    t->rst_n = 0; t->dip = 0xBF; t->kbd_rx = 1; t->rs_rxd = 1; t->miso = 1; t->ld_sel = 0; t->ld_we = 0; t->ld_addr = 0; t->ld_din = 0;
    for (int i = 0; i < 10; i++) { tick_hi(); tick_lo(); }
    t->rst_n = 1;
    long tt = 0; const long TMAX = getenv("TMAX") ? atol(getenv("TMAX")) : 600000000;
    uint8_t sck_p = t->sck, cs_p = t->cs_n; bool shown = false;
    while (t->cpu_pc != 0x0400 && tt < TMAX && !t->cpu_unimpl) {
        uint8_t mosi_pre = t->mosi;
        tick_hi();
        uint8_t sck = t->sck, cs = t->cs_n;
        if (!cs && cs_p) { nbits = 0; obyte = 0xFF; miso_r = 1; }
        if (!cs && sck && !sck_p) { rxs = (rxs << 1) | mosi_pre; nbits++; if (nbits == 8) rx_byte(rxs); }
        if (!cs && !sck && sck_p) {
            if (nbits == 8) { nbits = 0; if (rq_rd < rq.size()) obyte = rq[rq_rd++]; else obyte = 0xFF; miso_r = obyte >> 7; }
            else miso_r = (obyte >> (7 - nbits)) & 1;
        }
        sck_p = sck; cs_p = cs; t->miso = cs ? 1 : miso_r;
        tick_lo(); tt++;
        if (!shown && t->ldr_status == 0x10) { shown = true; printf("loader status 10 at t=%ld; screen:\n", tt); auto r = t->rootp; for (int row = 0; row < 12; row++) { char ln[81]; for (int c = 0; c < 80; c++) { int ch = r->fm11_main_top__DOT__sub__DOT__cvc[row * 80 + c]; ln[c] = (ch >= 32 && ch < 127) ? ch : ' '; } ln[80] = 0; printf("  |%s\n", ln); } }
        { static int dp = 0; if (getenv("DONELOG") && (t->ldr_done != dp || t->rootp->fm11_main_top__DOT__crst != 0)) { static long lastp = -100; if (tt - lastp > 3 || 1) printf("%ld done=%d crst=%d pc=%04x\n", tt, t->ldr_done, t->rootp->fm11_main_top__DOT__crst, t->cpu_pc); lastp = tt; dp = t->ldr_done; } }
        if (getenv("PCLOG")) { static bool seen[1024]; int pg = t->cpu_pc >> 6; if (!seen[pg]) { seen[pg] = true; printf("%ld pg %04x st=%02x\n", tt, t->cpu_pc, t->ldr_status); } }
        if (tt % 10000000 == 0) { printf("t=%ld pc=%04x st=%02x\n", tt, t->cpu_pc, t->ldr_status); fflush(stdout); }
    }
    const bool pc_ok = (t->cpu_pc == 0x0400);
    printf("stopped: t=%ld pc=%04x unimpl=%d status=%02x done=%d\n", tt, t->cpu_pc, t->cpu_unimpl, t->ldr_status, t->ldr_done);
    // ROM が窓へ届いたか
    int bad = 0; auto cmpf = [&](const std::string& fn, int base, int n, const char* nm) { if (fn.empty()) return; FILE* g = fopen(fn.c_str(), "rb"); if (!g) { printf("%s open error\n", nm); bad++; return; } std::vector<uint8_t> b(n); if (fread(b.data(), 1, n, g) != (size_t)n) { printf("%s short\n", nm); bad++; } fclose(g); int d = 0; for (int k = 0; k < n; k++) if (rd_b(base + k) != b[k]) d++; printf("%s in SDRAM: %d differences\n", nm, d); bad += d != 0; };
    cmpf(subef, 0x100000, 4096, "SUBSYSE"); cmpf(subf, 0x104000, 16384, "SUBSYS");
    if (!bootf.empty()) { FILE* g = fopen(bootf.c_str(), "rb"); uint8_t b[4096]; if (g && fread(b, 1, 4096, g) == 4096) { int d = 0; for (int k = 0; k < 4096; k++) if (t->rootp->fm11_main_top__DOT__bootrom[k] != b[k]) d++; printf("BOOT.ROM in BSRAM: %d differences\n", d); bad += d != 0; } if (g) fclose(g); }
    if (!pngf.empty()) { vcap = true; vframes = 0; long g = 0; while (vframes < 4 && g++ < 200000000) { tick_hi(); tick_lo(); }
        long lit = 0; for (auto v : vfb) if (v) lit++; printf("video frame captured: lit pixels %ld\n", lit); write_png(pngf.c_str(), vfb); }
    int ok = 1; for (int k = 0; k < 128; k++) if (rd_b(0x400 + k) != img[k]) ok = 0;
    printf("IPL at $0400 matches image[0..127]: %d   first bytes %02x %02x %02x %02x\n", ok, rd_b(0x400), rd_b(0x401), rd_b(0x402), rd_b(0x403));
    { int expd = 0xBF; for (int i = 1; i < argc; i++) if (!strncmp(argv[i], "+EXPDIP=", 8)) expd = strtol(argv[i] + 8, 0, 0);
      int got = t->rootp->fm11_main_top__DOT__dip_eff; printf("dip_eff = %02x (expected %02x), mode400_eff = %d\n", got, expd, (int)t->rootp->fm11_main_top__DOT__mode400_eff); if (got != expd) bad++; }
    { int expf = 1; for (int i = 1; i < argc; i++) if (!strncmp(argv[i], "+EXPFAST=", 9)) expf = strtol(argv[i] + 9, 0, 0);   // v0.4: FM11.CFG の FDC_FAST
      int gotf = t->rootp->fm11_main_top__DOT__fdc_fast_eff; printf("fdc_fast_eff = %d (expected %d)\n", gotf, expf); if (gotf != expf) bad++; }
    puts(pc_ok && ok && !bad ? "LDR BOOT PASS" : "LDR BOOT FAIL");
    delete t; return 0;
}
