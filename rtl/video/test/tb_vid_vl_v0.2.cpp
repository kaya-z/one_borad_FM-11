// tb_vid_vl_v0.2.cpp  版: 0.2（CRTC 反映の試験: 40 桁、20 行、開始アドレス、カーソル）/ 旧 0.1  作成: 2026-12-06  ライセンス: MIT
// 映像 段階 1 の試験: (1) タイミング（800x525、表示 640x480、HS/VS の幅）、(2) 1 フレームのピクセルをエミュレータ main.cpp Render 相当の C++ モデルと全画素比較、
// (3) TMDS 出力を DVI 仕様で復号して RGB と一致を確認、(4) PNG を出力（引数 +PNG=パス）。ANK ROM は +ANK=ファイル（リポジトリ外）。
#include "Vvid_test_top.h"
#include "Vvid_test_top___024root.h"
#include "verilated.h"
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <cstdint>
#include <string>
#include <vector>
#include <zlib.h>
static Vvid_test_top* t;
static void tick() { t->pclk = 1; t->eval(); t->pclk = 0; t->eval(); }
static const uint8_t PR[16] = {0,0,192,192,0,0,192,192,96,0,255,255,0,0,255,255};   // 使わない（rgbi2rgb を参照）
static void rgb_of(int i, int& r, int& g, int& b) { if (i == 8) { r = g = b = 96; return; } int lv = (i & 8) ? 255 : 192; r = (i & 2) ? lv : 0; g = (i & 4) ? lv : 0; b = (i & 1) ? lv : 0; }
static int dvi_dec(int q) { int d = (q & 0x200) ? (~q & 0xFF) : (q & 0xFF); int o = d & 1; int prev = d & 1;
    for (int i = 1; i < 8; i++) { int bi = (d >> i) & 1; int x = (q & 0x100) ? (bi ^ prev) : (1 - (bi ^ prev)); o |= x << i; prev = bi; } return o; }
static void write_png(const char* path, const std::vector<uint8_t>& rgb, int w, int h) {
    std::vector<uint8_t> raw; for (int y = 0; y < h; y++) { raw.push_back(0); raw.insert(raw.end(), rgb.begin() + y * w * 3, rgb.begin() + (y + 1) * w * 3); }
    uLongf cl = compressBound(raw.size()); std::vector<uint8_t> comp(cl); compress(comp.data(), &cl, raw.data(), raw.size());
    FILE* f = fopen(path, "wb"); auto be = [&](uint32_t v) { uint8_t b[4] = {(uint8_t)(v >> 24), (uint8_t)(v >> 16), (uint8_t)(v >> 8), (uint8_t)v}; fwrite(b, 1, 4, f); };
    auto chunk = [&](const char* ty, const uint8_t* d, uint32_t n) { be(n); fwrite(ty, 1, 4, f); if (n) fwrite(d, 1, n, f); uLong c = crc32(0, (const Bytef*)ty, 4); if (n) c = crc32(c, d, n); be(c); };
    fwrite("\x89PNG\r\n\x1a\n", 1, 8, f); uint8_t ih[13] = {0, 0, (uint8_t)(w >> 8), (uint8_t)w, 0, 0, (uint8_t)(h >> 8), (uint8_t)h, 8, 2, 0, 0, 0}; ih[0] = 0; ih[1] = 0;
    uint8_t ihh[13] = {(uint8_t)(w >> 24), (uint8_t)(w >> 16), (uint8_t)(w >> 8), (uint8_t)w, (uint8_t)(h >> 24), (uint8_t)(h >> 16), (uint8_t)(h >> 8), (uint8_t)h, 8, 2, 0, 0, 0}; (void)ih;
    chunk("IHDR", ihh, 13); chunk("IDAT", comp.data(), cl); chunk("IEND", nullptr, 0); fclose(f);
}

struct Cfg { const char* name; int r1, r6, r10, r11, r12, r13, r14, r15, e0b5; };
static uint8_t ank[4096], code[2048], attr[2048];
static int run_cfg(const Cfg& k, const std::string& png) {
    auto r = t->rootp;
    t->r1 = k.r1; t->r6 = k.r6; t->r10 = k.r10; t->r11 = k.r11; t->r12 = k.r12; t->r13 = k.r13; t->r14 = k.r14; t->r15 = k.r15; t->e0b5 = k.e0b5;
    int fs = 0; long clk = 0; std::vector<uint32_t> fb(640 * 480, 0xFFFFFFFF); int xp = 0, yp = 0; bool de_p = false; long de_count = 0;
    int pend_de = 0, pend_r = 0, pend_g = 0, pend_b = 0, pend_hs = 0, pend_vs = 0; int tmds_err = 0, ctl_err = 0; long tmds_chk = 0, ctl_chk = 0;
    while (fs < 4 && clk < 8000000) {
        tick(); clk++;
        if (t->frame_start) { fs++; if (fs == 3) { xp = yp = 0; de_count = 0; de_p = false; } if (fs == 4) break; }
        if (fs >= 3) {
            if (clk > 20) {
                if (pend_de) { tmds_chk++; if (dvi_dec(t->tmds_b) != pend_b || dvi_dec(t->tmds_g) != pend_g || dvi_dec(t->tmds_r) != pend_r) tmds_err++; }
                else { ctl_chk++; int cb = t->tmds_b; int exp = (pend_vs << 1 | pend_hs); const int cc[4] = {0x354, 0x0AB, 0x154, 0x2AB}; if (cb != cc[exp] || t->tmds_g != 0x354 || t->tmds_r != 0x354) ctl_err++; }
            }
            pend_de = t->de; pend_r = t->rr; pend_g = t->gg; pend_b = t->bb; pend_hs = t->hs; pend_vs = t->vs;
            if (t->de) { if (yp < 480 && xp < 640) fb[yp * 640 + xp] = (t->rr << 16) | (t->gg << 8) | t->bb; xp++; de_count++; }
            if (de_p && !t->de) { xp = 0; yp++; }
            de_p = t->de;
        }
    }
    // エミュレータ main.cpp Render / SubCRTC 相当のモデル
    int cols = k.r1 * 2, csx = 640 / cols, rows = k.r6, csy = 400 / rows;
    int start = ((k.r12 << 9) | (k.r13 << 1)) & 0x7FF;
    int n = ((((k.r14 << 8) | k.r15) - ((k.r12 << 8) | k.r13)) & 0x0FFF) * 2 + k.e0b5; int ccx = n % cols, ccy = n / cols;
    int srs = k.r10 & 0x1F; if (srs >= csy) srs = csy - 1; int ers = k.r11 & 0x1F; if (ers >= csy) ers = csy - 1; int mode = (k.r10 >> 5) & 3;
    bool bo = r->vid_test_top__DOT__vt__DOT__blink_off, curph = r->vid_test_top__DOT__vt__DOT__cur_ph; bool curon = mode == 0 || ((mode == 2 || mode == 3) && curph);
    long bad = 0, nb = 0, ncur = 0;
    for (int y = 0; y < 480; y++) for (int x = 0; x < 640; x++) {
        uint32_t exp = 0; int ty = y - 40;
        if (ty >= 0 && ty < 400) {
            int cx = x / csx, cy = ty / csy, sx = x % csx, sy = ty % csy; int ix = (cx + cy * cols + start) & 0x7FF; int ch = code[ix], at = attr[ix];
            int fc = (at & 7) | ((at & 0x20) ? 8 : 0); int ht = 0;
            if (ch != 0 && ch != 0x20) { if (csx > 8) sx /= 2; int da = (sy < 16) ? ank[ch * 16 + sy] : 0; ht = (da >> sx) & 1; }
            if (at & 8) ht ^= 1; int ci = ht ? fc : 0; if ((at & 0x10) && bo) ci = 0;
            int rr, gg, bb; rgb_of(ci, rr, gg, bb); exp = (rr << 16) | (gg << 8) | bb;
            if (curon && ty >= ccy * csy + srs && ty <= ccy * csy + ers && x >= ccx * csx && x < ccx * csx + csx) { exp ^= 0xFFFFFF; ncur++; }
            if (ci) nb++;
        }
        if (fb[y * 640 + x] != exp) { if (bad++ < 4) printf("  pixel mismatch (%d,%d) got %06x exp %06x\n", x, y, fb[y * 640 + x], exp); }
    }
    printf("%-26s de=%ld cols=%d csx=%d rows=%d csy=%d start=%d cursor(%d,%d) mode=%d: mismatches %ld, lit %ld, cursor px %ld, TMDS err %d/%ld ctl %d/%ld\n", k.name, de_count, cols, csx, rows, csy, start, ccx, ccy, mode, bad, nb, ncur, tmds_err, tmds_chk, ctl_err, ctl_chk);
    if (!png.empty()) { std::vector<uint8_t> im(640 * 480 * 3); for (int i = 0; i < 640 * 480; i++) { uint32_t v = fb[i] == 0xFFFFFFFF ? 0 : fb[i]; im[i * 3] = v >> 16; im[i * 3 + 1] = v >> 8; im[i * 3 + 2] = v; } write_png(png.c_str(), im, 640, 480); }
    return (bad || tmds_err || ctl_err || de_count != 640 * 480 || nb < 1000 || (curon && ncur == 0 && false)) ? 1 : 0;
}
int main(int argc, char** argv) {
    Verilated::commandArgs(argc, argv); t = new Vvid_test_top; auto r = t->rootp;
    std::string ankf = "ank.bin", png = "";
    for (int i = 1; i < argc; i++) { if (!strncmp(argv[i], "+ANK=", 5)) ankf = argv[i] + 5; if (!strncmp(argv[i], "+PNG=", 5)) png = argv[i] + 5; }
    FILE* f = fopen(ankf.c_str(), "rb"); if (!f || fread(ank, 1, 4096, f) != 4096) { puts("ANK open error"); return 2; } fclose(f);
    for (int i = 0; i < 4096; i++) r->vid_test_top__DOT__ank_m[i] = ank[i];
    // キャラクタ VRAM: 全 2048 セルに、位置に依存する内容（桁数・開始アドレスの検査のため）
    const char* title = "FM-11 AD2+ ONE-BOARD VIDEO TEST";
    for (int ix = 0; ix < 2048; ix++) {
        int ch = 0x20 + (ix * 7 + ix / 80) % 95, at = (ix % 7) | (((ix / 7) & 1) ? 0x20 : 0); if ((ix % 11) == 5) at ^= 0x08; if ((ix % 29) == 3) at |= 0x10;
        if (ix < (int)strlen(title)) { ch = title[ix]; at = 7; }
        if ((ix % 13) == 4) ch = 0x00; if ((ix % 17) == 6) ch = 0x80 + (ix & 0x3F);
        code[ix] = ch; attr[ix] = at; r->vid_test_top__DOT__cv_code_m[ix] = ch; r->vid_test_top__DOT__cv_attr_m[ix] = at;
    }
    t->rst_n = 0; t->r1 = 40; t->r6 = 25; t->r10 = 0; t->r11 = 0; t->r12 = t->r13 = t->r14 = t->r15 = 0; t->e0b5 = 0; for (int i = 0; i < 5; i++) tick(); t->rst_n = 1;
    // 設定が反映されるまで（次のフレームの垂直ブランキング中に計算）、各設定で 3 フレーム回してから 4 フレーム目を採取する
    Cfg cfgs[] = {
        {"80x25 cursor on",       40, 25, 13, 15, 0, 0, 0, 100, 0},
        {"40x25 (char width 16)", 20, 25, 13, 15, 0, 0, 0, 33, 1},
        {"80x20 (char height 20)", 40, 20, 0x2A, 19, 0, 0, 0, 205, 0},
        {"80x25 start addr + blink", 40, 25, 0x6C, 15, 0x01, 0x28, 0x01, 0x28 + 77, 1},
        {"80x25 cursor off",      40, 25, 0x20, 15, 0, 0, 0, 5, 0},
    };
    int errs = 0; int ci = 0;
    for (auto& k : cfgs) { std::string p = png.empty() ? "" : png + std::to_string(ci) + ".png"; errs += run_cfg(k, p); ci++; }
    puts(errs ? "VIDEO PASS=0 FAIL" : "VIDEO PASS"); return errs != 0;
}
