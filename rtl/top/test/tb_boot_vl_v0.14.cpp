// tb_boot_vl_v0.12.cpp 版0.12（v0.11 から: 環境変数 RING=<hex PC> でメイン PC がその値に達した時点で停止し、直前 64 命令の PC と（RINGIO=1 なら）I/O アクセスを表示）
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
    std::string romf = "boot6809.rom", fdf = "fb2hd00.img";
    for (auto& x : mem) x = 0;
    std::string ankf, pngf;
    for (int i = 1; i < argc; i++) { if (!strncmp(argv[i], "+ANK=", 5)) ankf = argv[i] + 5; if (!strncmp(argv[i], "+PNG=", 5)) pngf = argv[i] + 5; }
    for (int i = 1; i < argc; i++) { if (!strncmp(argv[i], "+ROM=", 5)) romf = argv[i] + 5; if (!strncmp(argv[i], "+FD=", 4)) fdf = argv[i] + 4; }
    t = new Vfm11_main_top;
    for (int i = 1; i < argc; i++) {
        if (!strncmp(argv[i], "+SUBE=", 6)) { FILE* g = fopen(argv[i] + 6, "rb"); static uint8_t b[4096]; if (g && fread(b, 1, 4096, g) == 4096) for (int k = 0; k < 4096; k++) wr_b(0x100000 + k, b[k]); if (g) fclose(g); else puts("SUBE open error"); }
        if (!strncmp(argv[i], "+SUB=", 5)) { FILE* g = fopen(argv[i] + 5, "rb"); static uint8_t b[16384]; if (g && fread(b, 1, 16384, g) == 16384) for (int k = 0; k < 16384; k++) wr_b(0x104000 + k, b[k]); if (g) fclose(g); else puts("SUB open error"); }
    }
    if (!ankf.empty()) { FILE* g = fopen(ankf.c_str(), "rb"); static uint8_t ab[4096]; if (g && fread(ab, 1, 4096, g) == 4096) for (int i = 0; i < 4096; i++) t->rootp->fm11_main_top__DOT__video__DOT__ank[i] = ab[i]; if (g) fclose(g); else puts("ANK open error"); }
    FILE* f = fopen(romf.c_str(), "rb"); if (!f) { puts("ROM open error"); return 2; }
    uint8_t rom[4096] = {0}; fread(rom, 1, 4096, f); fclose(f);
    for (int i = 0; i < 4096; i++) t->rootp->fm11_main_top__DOT__bootrom[i] = rom[i];
    static uint8_t img[1021696]; f = fopen(fdf.c_str(), "rb"); if (!f) { puts("FD open error"); return 2; } fread(img, 1, sizeof img, f); fclose(f);
    const int FD0LBA = 100; memcpy(&card[FD0LBA * 512], img, sizeof img);
    t->rst_n = 0; t->dip = getenv("DIP") ? strtol(getenv("DIP"), 0, 0) : 0xBF; t->kbd_rx = 1; t->rs_rxd = 1; t->miso = 1; t->ld_sel = 0; t->ld_we = 0; t->ld_addr = 0; t->ld_din = 0;
    for (int i = 0; i < 10; i++) { tick_hi(); tick_lo(); }
    t->rst_n = 1; for (int i = 0; i < 4; i++) { tick_hi(); tick_lo(); }
    ldw(0x49, 0); ldw(0x40, 0); ldw(0x41, 0); ldw(0x42, 0); ldw(0x43, 0); ldw(0x44, FD0LBA >> 8); ldw(0x45, FD0LBA & 255);
    ldw(0x46, 0x07); ldw(0x47, 0xCC); ldw(0x48, 0); ldw(0x70, 1);
    if (getenv("HD")) { const int HDLBA = 3000; FILE* hf = fopen(getenv("HD"), "rb"); if (!hf) { puts("HD open error"); return 2; } size_t hn = fread(&card[(size_t)HDLBA * 512], 1, (size_t)(24 << 20), hf); fclose(hf); unsigned ns = (unsigned)(hn / 512);
        ldw(0x49, 2); ldw(0x40, 2); ldw(0x41, 0); ldw(0x42, 0); ldw(0x43, 0); ldw(0x44, HDLBA >> 8); ldw(0x45, HDLBA & 255); ldw(0x46, ns >> 8); ldw(0x47, ns & 255); ldw(0x48, 0); ldw(0x72, 0x0C); printf("HD0 loaded: %u sectors\n", ns); }
    ldw(0x81, 1);
    int injc = 0, kvc = 0;
    long tt = 0; const long TMAX = getenv("TMAX") ? atol(getenv("TMAX")) : 400000000;
    uint8_t sck_p = t->sck, cs_p = t->cs_n;
    while (t->cpu_pc != 0x0400 && tt < TMAX && !t->cpu_unimpl) {
        // 立ち上がり前の出力でメモリ・モデルの次入力を決める
        uint8_t mosi_pre = t->mosi;
        tick_hi();
        // SPI イベント
        uint8_t sck = t->sck, cs = t->cs_n;
        if (!cs && cs_p) { nbits = 0; obyte = 0xFF; miso_r = 1; }
        if (!cs && sck && !sck_p) { rxs = (rxs << 1) | mosi_pre; nbits++; if (nbits == 8) rx_byte(rxs); }
        if (!cs && !sck && sck_p) {
            if (nbits == 8) { nbits = 0; if (rq_rd < rq.size()) obyte = rq[rq_rd++]; else obyte = 0xFF; miso_r = obyte >> 7; }
            else miso_r = (obyte >> (7 - nbits)) & 1;
        }
        sck_p = sck; cs_p = cs; t->miso = cs ? 1 : miso_r;
        tick_lo(); tt++;
        { static int pk = 0, pv = 0; auto r = t->rootp; int k = r->fm11_main_top__DOT__k_inj, v = r->fm11_main_top__DOT__k_v; if (k && !pk) injc++; if (v && !pv) kvc++; pk = k; pv = v; }
        if (getenv("RING")) { static unsigned ring[16384], rn = 0, last = 0xFFFFFFFF; static unsigned stop = strtoul(getenv("RING"), 0, 16);
            auto r = t->rootp; static int pre = 0, pw = 0; int re = r->fm11_main_top__DOT__cpu_re_io, we = r->fm11_main_top__DOT__cpu_we_io, a = r->fm11_main_top__DOT__io_a;
            if (getenv("RINGIO")) { if (pre && !re && a != 5) ring[rn++ & 16383] = 0x20000000 | (a << 8) | r->fm11_main_top__DOT__cpu_din; if (we && !pw) ring[rn++ & 16383] = 0x10000000 | (a << 8) | r->fm11_main_top__DOT__io_d; pre = re; pw = we; }
            if (t->cpu_pc != last) { last = t->cpu_pc; { unsigned q = last; bool lp = (q >= 0x55da && q <= 0x55df) || (q >= 0x5ad2 && q <= 0x5ad6) || (q >= 0x55b1 && q <= 0x55b8); if (!lp) ring[rn++ & 16383] = last; } if (last == stop) { printf("RING stop at t=%ld\n", tt); printf("mem FF10:"); for (int k = 0xFF10; k < 0xFF30; k++) printf(" %02x", rd_b(k)); puts(""); for (unsigned i = rn > 16000 ? rn - 16000 : 0; i < rn; i++) { unsigned v = ring[i & 16383]; if (v >> 28) printf("   %s %02x %02x\n", (v >> 28) == 2 ? "R" : "W", (v >> 8) & 255, v & 255); else printf("%04x\n", v); } break; } } }
        if (getenv("REGLOG") && t->cpu_pc >= 0x51e7 && t->cpu_pc < 0x5219) { static int n2 = 0; if (n2++ < 1) { auto r = t->rootp; printf("ERRPC=%04x X=%04x Y=%04x A=%02x B=%02x\n", t->cpu_pc, r->fm11_main_top__DOT__o_x, r->fm11_main_top__DOT__o_y, r->fm11_main_top__DOT__o_a, r->fm11_main_top__DOT__o_b); } }
        if (getenv("PCLOG2")) { static bool seen2[1024]; int pg = t->sub_pc >> 6; if (!seen2[pg]) { seen2[pg] = true; printf("%ld sub pg %04x\n", tt, t->sub_pc); } }
        if (getenv("PCLOG")) { static bool seen[1024]; int pg = t->cpu_pc >> 6; if (!seen[pg]) { seen[pg] = true; printf("%ld pg %04x\n", tt, t->cpu_pc); } }
        if (tt % 10000000 == 0) { printf("t=%ld pc=%04x\n", tt, t->cpu_pc); fflush(stdout); }
    }
    const bool pc_ok = (t->cpu_pc == 0x0400);   // v0.7: 映像取り込みでCPUが進むため、停止時点で判定
    printf("stopped: t=%ld pc=%04x unimpl=%d\n", tt, t->cpu_pc, t->cpu_unimpl);
    if (getenv("KBDDBG")) { auto r = t->rootp; printf("kbd: wp=%d rp=%d e4b0=%d inj_count=%d k_v_count=%d nmi_mask=%d\n", (int)r->fm11_main_top__DOT__kbd__DOT__wp, (int)r->fm11_main_top__DOT__kbd__DOT__rp, (int)r->fm11_main_top__DOT__sub_e4b0, injc, kvc, (int)r->fm11_main_top__DOT__sub__DOT__nmi_mask); }
    if (getenv("POST")) { long pn = atol(getenv("POST")); int pre = 0, pa = 0, pw = 0; long nlog = 0; for (long g = 0; g < pn; g++) { uint8_t mosi_pre = t->mosi; tick_hi(); { uint8_t sck = t->sck, cs = t->cs_n; if (!cs && cs_p) { nbits = 0; obyte = 0xFF; miso_r = 1; } if (!cs && sck && !sck_p) { rxs = (rxs << 1) | mosi_pre; nbits++; if (nbits == 8) rx_byte(rxs); } if (!cs && !sck && sck_p) { if (nbits == 8) { nbits = 0; if (rq_rd < rq.size()) obyte = rq[rq_rd++]; else obyte = 0xFF; miso_r = obyte >> 7; } else miso_r = (obyte >> (7 - nbits)) & 1; } sck_p = sck; cs_p = cs; t->miso = cs ? 1 : miso_r; } tick_lo();
            if (getenv("IOLOG")) { auto r = t->rootp; int re = r->fm11_main_top__DOT__cpu_re_io, we = r->fm11_main_top__DOT__cpu_we_io, a = r->fm11_main_top__DOT__io_a;
                if (pre && !re) { if (((pa >= 0x18 && pa <= 0x1f) || (pa >= 0x30 && pa <= 0x3f) || (pa >= 3 && pa <= 5) || (pa >= 0xc0 && pa <= 0xc3) || pa == 0x23 || pa == 0x2c) && nlog++ < 3000) printf("%ld R %02x -> %02x pc=%04x\n", g, pa, r->fm11_main_top__DOT__cpu_din, t->cpu_pc); }
                if (we && !pw) { if (((a >= 0x18 && a <= 0x1f) || (a >= 0x30 && a <= 0x3f) || (a >= 3 && a <= 5) || (a >= 0xc0 && a <= 0xc3) || a == 0x23 || a == 0x2c) && nlog++ < 3000) printf("%ld W %02x <- %02x pc=%04x\n", g, a, r->fm11_main_top__DOT__io_d, t->cpu_pc); }
                { static int pbr=0,pbd=0; int br=r->fm11_main_top__DOT__b_req, bd=r->fm11_main_top__DOT__b_done; if (br&&!pbr) printf("%ld BREQ file=%d off=%u len=%d wr=%d\n", g, (int)r->fm11_main_top__DOT__b_file, (unsigned)r->fm11_main_top__DOT__b_off, (int)r->fm11_main_top__DOT__b_len, (int)r->fm11_main_top__DOT__b_wr); if (bd&&!pbd) printf("%ld BDONE err=%d sd_ready=%d\n", g, (int)r->fm11_main_top__DOT__b_err, (int)r->fm11_main_top__DOT__sd_ready); static int pst=-1; int cs=r->fm11_main_top__DOT__st__DOT__u_blk__DOT__st; if (cs!=pst && g>3340000 && g<3360000) printf("%ld SVCST %d lkv=%d lkns=%d rem=%u\n", g, cs, (int)r->fm11_main_top__DOT__st__DOT__lk_valid, (int)r->fm11_main_top__DOT__st__DOT__lk_ns, (unsigned)r->fm11_main_top__DOT__st__DOT__u_blk__DOT__rem); pst=cs; pbr=br; pbd=bd; } pre = re; pw = we; if (re) pa = a; if (t->cpu_pc == 0x057f) { printf("hit 057f at %ld\n", g); break; } } } printf("post-run %ld clocks, main pc=%04x sub pc=%04x unimpl=%d/%d\n", pn, t->cpu_pc, t->sub_pc, t->cpu_unimpl, t->sub_unimpl); }
    if (getenv("DUMPCV")) { auto r = t->rootp; for (int row = 0; row < 8; row++) { printf("cv row%d:", row); for (int i = 0; i < 40; i++) printf(" %02x/%02x", r->fm11_main_top__DOT__sub__DOT__cvc[row * 40 + i], r->fm11_main_top__DOT__sub__DOT__cva[row * 40 + i]); printf("\n"); }
        printf("crtc r1=%d r6=%d r10=%02x r11=%02x r12=%02x r13=%02x r14=%02x r15=%02x e0b5=%d\n", t->rootp->fm11_main_top__DOT__c_r1, t->rootp->fm11_main_top__DOT__c_r6, t->rootp->fm11_main_top__DOT__c_r10, t->rootp->fm11_main_top__DOT__c_r11, t->rootp->fm11_main_top__DOT__c_r12, t->rootp->fm11_main_top__DOT__c_r13, t->rootp->fm11_main_top__DOT__c_r14, t->rootp->fm11_main_top__DOT__c_r15, (int)t->rootp->fm11_main_top__DOT__c_e0b5); }
    if (!pngf.empty()) { vcap = true; vframes = 0; long g = 0; while (vframes < 4 && g++ < 200000000) { tick_hi(); tick_lo(); }
        long lit = 0; for (auto v : vfb) if (v) lit++; printf("video frame captured: lit pixels %ld\n", lit); write_png(pngf.c_str(), vfb); printf("wrote %s\n", pngf.c_str()); }
    if (getenv("DUMPMEM")) { printf("mem10:"); for (int k = 0x10; k < 0x20; k++) printf(" %02x", rd_b(k)); puts(""); }
    int ok = 1; for (int k = 0; k < 128; k++) if (rd_b(0x400 + k) != img[k]) ok = 0;
    printf("IPL at $0400 matches image[0..127]: %d   first bytes %02x %02x %02x %02x\n", ok, rd_b(0x400), rd_b(0x401), rd_b(0x402), rd_b(0x403));
    printf("shram[$FC80..]:"); for (int i = 0x80; i < 0xC0; i++) printf(" %02x", t->rootp->fm11_main_top__DOT__shram[i]); puts("");
    { auto r = t->rootp; printf("sub: pc=%04x unimpl=%d busy_f=%d fd04=%02x fx05=%02x nmi_mask=%d beep=%d\n", t->sub_pc, t->sub_unimpl, r->fm11_main_top__DOT__sub__DOT__busy_f, r->fm11_main_top__DOT__sub__DOT__fd04, r->fm11_main_top__DOT__sub__DOT__fx05, r->fm11_main_top__DOT__sub__DOT__nmi_mask, t->beep);
      printf("shared RAM:"); for (int i = 0; i < 128; i++) { printf(" %02x", r->fm11_main_top__DOT__sub__DOT__shr[i]); } puts(""); }
    puts(pc_ok && ok ? "BOOT PASS" : "BOOT FAIL");
    delete t; return 0;
}
