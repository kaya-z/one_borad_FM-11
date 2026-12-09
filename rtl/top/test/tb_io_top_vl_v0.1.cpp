// tb_io_top_vl_v0.1.cpp  版: 0.1  作成: 2026-12-06  トップレベルのキーボード/RS232C/漢字 ROM 試験（サブ: subio、メイン: mainio）
// （2026-12-06 追記: SDRAM モデルを BL=1・逆相クロック取り込み 3 クロックに変更。sdram_ctrl v0.4 用）
// tb_subvram_vl_v0.1.cpp（tb_boot_vl_v0.7 の SDRAM モデル部を流用。BL=8 対応）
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

static void tick_lo() { t->clk = 0; t->eval(); }
int main(int argc, char** argv) {
    Verilated::commandArgs(argc, argv);
    std::string subf, romf; for (int i = 1; i < argc; i++) { if (!strncmp(argv[i], "+SUB=", 5)) subf = argv[i] + 5; if (!strncmp(argv[i], "+ROM=", 5)) romf = argv[i] + 5; }
    for (auto& x : mem) x = 0;
    t = new Vfm11_main_top;
    { FILE* g = fopen(subf.c_str(), "rb"); static uint8_t b[16384]; if (!g || fread(b, 1, 16384, g) != 16384) { puts("SUB open error"); return 2; } fclose(g); for (int k = 0; k < 16384; k++) wr_b(0x104000 + k, b[k]); }
    { FILE* g = fopen(romf.c_str(), "rb"); static uint8_t b[4096]; if (!g || fread(b, 1, 4096, g) != 4096) { puts("ROM open error"); return 2; } fclose(g); for (int k = 0; k < 4096; k++) t->rootp->fm11_main_top__DOT__bootrom[k] = b[k]; }
    for (int k = 0; k < 0x40000; k++) wr_b(0x140000 + k, (uint8_t)((k * 13 + 5) & 0xFF));   // 漢字イメージの模型
    t->rst_n = 0; t->dip = 0xBF; t->kbd_rx = 1; t->rs_rxd = 1; t->miso = 1; t->ld_sel = 0; t->ld_we = 0; t->ld_addr = 0; t->ld_din = 0;
    for (int i = 0; i < 10; i++) { tick_hi(); tick_lo(); }
    t->rst_n = 1;
    // UART: キーボード 115200（469 クロック/ビット）、RS232C 9600（5625 クロック/ビット）
    const int KB = 469, RB = 5625; const uint8_t keys[5] = {0x41, 0x42, 0x43, 0x44, 0x45};   // 3 つ目はサブの 2 回目の $AFED 読み出しが取り出して捨てる（エミュレータ同様）
    std::vector<int> kbits; for (int n = 0; n < 5; n++) { kbits.push_back(0); for (int i = 0; i < 8; i++) kbits.push_back((keys[n] >> i) & 1); kbits.push_back(1); kbits.push_back(1); }
    int rxbyte = 0x5C; std::vector<int> rbits; rbits.push_back(0); for (int i = 0; i < 8; i++) rbits.push_back((rxbyte >> i) & 1); rbits.push_back(1);
    long KSTART = 3000, RSTART = 3000; int txcap = -1; int txs = 0; long txt = 0; int txb = 0;
    const long NC = 3000000;
    for (long c = 0; c < NC; c++) {
        if (c >= KSTART) { long k = (c - KSTART) / KB; t->kbd_rx = (k < (long)kbits.size()) ? kbits[k] : 1; }
        if (c >= RSTART) { long k = (c - RSTART) / RB; t->rs_rxd = (k < (long)rbits.size()) ? rbits[k] : 1; }
        tick_hi(); tick_lo();
        // rs_txd の復号（開始ビットの中央で標本化）
        if (txs == 0) { if (!t->rs_txd) { txs = 1; txt = c + RB / 2; txb = 0; txcap = 0; } }
        else if (c == txt) {
            if (txs == 1) { if (t->rs_txd) txs = 0; else { txs = 2; txt = c + RB; } }
            else if (txs == 2) { txcap |= (t->rs_txd << txb); txb++; txt = c + RB; if (txb == 8) txs = 3; }
            else if (txs == 3) { txs = 4; }
        }
        if (txs == 3 && c == txt - 1) {}
    }
    auto r = t->rootp; int bad = 0;
    auto chk = [&](const char* n, uint32_t got, uint32_t exp) { if (got != exp) { bad++; printf("MISMATCH %s: got %02x exp %02x\n", n, got, exp); } else printf("ok %s = %02x\n", n, got); };
    auto kb = [&](int g, int off) { return (uint32_t)((((g * 32) + off) * 13 + 5) & 0xFF); };
    chk("done marker sub $9F9F", r->fm11_main_top__DOT__sub__DOT__shr[0x1F], 0xAA);
    chk("done marker main $0320", rd_b(0x320), 0xA5);
    for (int i = 0; i < 4; i++) { char n[48]; snprintf(n, sizeof n, "kanji G=021 row %d left", i); chk(n, r->fm11_main_top__DOT__sub__DOT__shr[i * 2], kb(0x021, i * 2)); snprintf(n, sizeof n, "kanji G=021 row %d right", i); chk(n, r->fm11_main_top__DOT__sub__DOT__shr[i * 2 + 1], kb(0x021, i * 2 + 1)); }
    chk("kanji G=1001 left", r->fm11_main_top__DOT__sub__DOT__shr[8], kb(0x1001, 0));
    chk("kanji G=1001 right", r->fm11_main_top__DOT__sub__DOT__shr[9], kb(0x1001, 1));
    chk("kanji 17th $AFF6 read = 0", r->fm11_main_top__DOT__sub__DOT__shr[10], 0x00);
    chk("sub key 1 high", r->fm11_main_top__DOT__sub__DOT__shr[0x10], 0x00); chk("sub key 1 low", r->fm11_main_top__DOT__sub__DOT__shr[0x11], 0x41);
    chk("sub key 2 high", r->fm11_main_top__DOT__sub__DOT__shr[0x12], 0x00); chk("sub key 2 low", r->fm11_main_top__DOT__sub__DOT__shr[0x13], 0x42);
    chk("main key 1 $FD00", rd_b(0x310), 0xFE); chk("main key 1 $FD01", rd_b(0x311), 0x44);
    chk("main key 2 $FD00", rd_b(0x312), 0xFE); chk("main key 2 $FD01", rd_b(0x313), 0x45);
    chk("8251 received byte", rd_b(0x300), 0x5C); chk("8251 status after receive (DSR, RxRDY, TxRDY)", rd_b(0x301) & 0x83, 0x83);
    chk("ch1 stub read", rd_b(0x302), 0x00);
    chk("8251 transmitted byte 'H'", txcap & 0xFF, 0x48);
    printf("sub pc=%04x unimpl=%d main pc=%04x\n", t->sub_pc, t->sub_unimpl, t->cpu_pc);
    puts(bad ? "IO INTEGRATION FAIL" : "IO INTEGRATION PASS"); return bad;
}
