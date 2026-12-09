// tb_vid_vl_v0.1.cpp  版: 0.1  作成: 2026-12-06  ライセンス: MIT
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
int main(int argc, char** argv) {
    Verilated::commandArgs(argc, argv); t = new Vvid_test_top; auto r = t->rootp;
    std::string ankf = "ank.bin", png = "";
    for (int i = 1; i < argc; i++) { if (!strncmp(argv[i], "+ANK=", 5)) ankf = argv[i] + 5; if (!strncmp(argv[i], "+PNG=", 5)) png = argv[i] + 5; }
    uint8_t ank[4096]; FILE* f = fopen(ankf.c_str(), "rb"); if (!f || fread(ank, 1, 4096, f) != 4096) { puts("ANK open error"); return 2; } fclose(f);
    for (int i = 0; i < 4096; i++) r->vid_test_top__DOT__ank_m[i] = ank[i];
    // キャラクタ VRAM: 25 行 x 80 桁（start_addr = 0）
    uint8_t code[2048] = {0}, attr[2048] = {0};
    const char* title = "FM-11 AD2+ ONE-BOARD VIDEO TEST  0123456789  abcdefghijklmnopqrstuvwxyz";
    for (int row = 0; row < 25; row++) for (int col = 0; col < 80; col++) {
        int ix = row * 80 + col; int at = 0, ch = 0x20;
        if (row == 0) { ch = col < (int)strlen(title) ? title[col] : 0x20; at = 7; }
        else if (row >= 2 && row < 18) { ch = 0x41 + (col % 26); int colr = (row - 2) % 8; int inten = ((row - 2) >= 8) ? 0x20 : 0; at = colr | inten; if (col >= 40) at ^= 0x08; }
        else if (row == 20) { ch = 0x80 + col; at = (col / 8) & 7 | 0x20; }
        else if (row == 22) { ch = (col & 1) ? 0x42 : 0x00; at = 0x10 | 7; }           // Blink
        else if (row == 24) { ch = 0x00; at = (col < 40) ? 0x0C : 0x01; }                // 空白 + Reverse
        code[ix] = ch; attr[ix] = at; r->vid_test_top__DOT__cv_code_m[ix] = ch; r->vid_test_top__DOT__cv_attr_m[ix] = at;
    }
    t->start_addr = 0; t->rst_n = 0; for (int i = 0; i < 5; i++) tick(); t->rst_n = 1;
    // 2 フレーム目を採取（1 フレーム目の途中から始まるので frame_start を 2 回数える）
    int fs = 0; long clk = 0; int errs = 0;
    std::vector<int> fb(640 * 480, -1); std::vector<uint32_t> rgbq(640 * 480, 0);
    long line_len_min = 1000, line_len_max = 0, hs_w_min = 1000, hs_w_max = 0, hsw = 0, vs_lines = 0; bool hs_p = false, vs_p = false; long last_hs = -1; int lines_in_frame = 0, frame_lines = 0;
    long de_count = 0; int xp = 0, yp = 0; bool de_p = false; int tmds_err = 0, tmds_chk = 0, ctl_err = 0, ctl_chk = 0;
    int pend_de = 0, pend_r = 0, pend_g = 0, pend_b = 0, pend_hs = 0, pend_vs = 0;
    while (fs < 3 && clk < 5000000) {
        tick(); clk++;
        if (t->frame_start) { fs++; if (fs == 2) { xp = yp = 0; de_count = 0; de_p = false; } if (fs == 3) break; }
        // TMDS 復号（1 クロック前の入力に対する出力）
        if (clk > 20) {
            if (pend_de) { tmds_chk++; if (dvi_dec(t->tmds_b) != pend_b || dvi_dec(t->tmds_g) != pend_g || dvi_dec(t->tmds_r) != pend_r) tmds_err++; }
            else { ctl_chk++; int cb = t->tmds_b; int exp = (pend_vs << 1 | pend_hs); const int cc[4] = {0x354, 0x0AB, 0x154, 0x2AB}; if (cb != cc[exp] || t->tmds_g != 0x354 || t->tmds_r != 0x354) ctl_err++; }
        }
        pend_de = t->de; pend_r = t->rr; pend_g = t->gg; pend_b = t->bb; pend_hs = t->hs; pend_vs = t->vs;
        if (fs == 2) {
            if (t->de) { if (yp < 480 && xp < 640) fb[yp * 640 + xp] = t->rgbi; xp++; de_count++; }
            if (de_p && !t->de) { xp = 0; yp++; }
            de_p = t->de;
        }
        // タイミング（フレーム 2 の間）
        if (fs == 2) {
            if (t->hs && !hs_p) { if (last_hs >= 0) { long ll = clk - last_hs; if (ll < line_len_min) line_len_min = ll; if (ll > line_len_max) line_len_max = ll; } last_hs = clk; hsw = 0; lines_in_frame++; }
            if (t->hs) hsw++; if (!t->hs && hs_p) { if (hsw < hs_w_min) hs_w_min = hsw; if (hsw > hs_w_max) hs_w_max = hsw; }
            if (t->vs && !vs_p) vs_lines = 0; if (t->vs && t->hs && !hs_p) vs_lines++;
            hs_p = t->hs; vs_p = t->vs;
        }
    }
    printf("de pixels: %ld (exp %d), line len %ld..%ld (exp 800), hs width %ld..%ld (exp 96), lines/frame %d (exp 525)\n", de_count, 640 * 480, line_len_min, line_len_max, hs_w_min, hs_w_max, lines_in_frame);
    if (de_count != 640 * 480 || line_len_min != 800 || line_len_max != 800 || hs_w_min != 96 || hs_w_max != 96 || lines_in_frame < 524 || lines_in_frame > 526) errs++;
    // 全画素比較（エミュレータ main.cpp Render 相当。Blink は DUT の blink_off を参照）
    bool bo = r->vid_test_top__DOT__vt__DOT__blink_off; long bad = 0, nb = 0;
    for (int y = 0; y < 480; y++) for (int x = 0; x < 640; x++) {
        int exp = 0; int ty = y - 40;
        if (ty >= 0 && ty < 400) {
            int cx = x / 8, cy = ty / 16, sx = x % 8, sy = ty % 16; int ix = cy * 80 + cx; int ch = code[ix], at = attr[ix];
            int fc = (at & 7) | ((at & 0x20) ? 8 : 0); int ht = 0;
            if (ch != 0 && ch != 0x20) ht = (ank[ch * 16 + sy] >> sx) & 1;
            if (at & 8) ht ^= 1; if (ht) exp = fc; if ((at & 0x10) && bo) exp = 0;
        }
        if (fb[y * 640 + x] != exp) { if (bad++ < 5) printf("pixel mismatch (%d,%d) got %d exp %d\n", x, y, fb[y * 640 + x], exp); }
        if (exp) nb++;
    }
    printf("pixel compare: mismatches %ld of %d (lit pixels %ld), blink_off=%d\n", bad, 640 * 480, nb, bo);
    printf("TMDS decode: data mismatches %d of %d, control mismatches %d of %d\n", tmds_err, tmds_chk, ctl_err, ctl_chk);
    if (bad || tmds_err || ctl_err || nb < 10000) errs++;
    if (!png.empty()) { std::vector<uint8_t> im(640 * 480 * 3); for (int i = 0; i < 640 * 480; i++) { int rr, gg, bb; rgb_of(fb[i] < 0 ? 0 : fb[i], rr, gg, bb); im[i * 3] = rr; im[i * 3 + 1] = gg; im[i * 3 + 2] = bb; } write_png(png.c_str(), im, 640, 480); printf("wrote %s\n", png.c_str()); }
    (void)PR; puts(errs ? "VIDEO FAIL" : "VIDEO PASS"); return errs != 0;
}
