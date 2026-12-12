// tb_gfx_vl_v0.2.cpp  版: 0.2（v0.1 から: 参照モデルの 400 ライン時の表示ページをエミュレータ main.cpp と同じ（(ページ*0x4000) & 0x38000）に直し、400 ライン・ページ 2（2 画面目）と ページ 1 の構成を追加。video v0.5 用。作成: 2026-12-12）
// （2026-12-06 追記: SDRAM モデルを BL=1・逆相クロック取り込み 3 クロックに変更。sdram_ctrl v0.4 用）
// tb_gfx_vl_v0.1.cpp  版: 0.1  作成: 2026-12-06  ライセンス: MIT
// グラフィック（段階 3）の試験: SDRAM モデル（BL=8）の VRAM（0x180000〜）にランダム・データを置き、表示側の合成出力（fm11_video の rgbi）を、エミュレータ main.cpp Render 相当のモデルと全画素比較する。
// 構成: (1) 200 ライン / 400 ライン、GVDad の非整列、ページ 0〜3、パレット・マスク、(2) テキストとの優先順位（テキスト色が 0 以外ならテキスト）、(3) $FDA0 によるテキスト/グラフィックの表示許可。
#include "Vgfx_test_top.h"
#include "Vgfx_test_top___024root.h"
#include "verilated.h"
#include <cstdio>
#include <cstdlib>
#include <cstdint>
#include <vector>
static Vgfx_test_top* t;
static const int CL = 2, T_RCD = 2, T_RP = 2, T_RFC = 5;
static std::vector<uint32_t> mem(1 << 21);
static long now = 0; static int errs = 0; static int init_st = 0; static long last_cmd_ref = -1;
static long act_t[4] = {-1000, -1000, -1000, -1000}; static bool bank_open[4]; static long bank_close[4] = {-1000, -1000, -1000, -1000}; static int act_row[4];
struct Rd { long due; uint32_t data; }; static std::vector<Rd> rds;
static void err(const char* m) { if (errs < 20) printf("MODEL ERROR @%ld: %s\n", now, m); errs++; }
static void model_step() {
    if (!t->rst_n) return;
    int cs = t->sd_cs_n, ras = t->sd_ras_n, cas = t->sd_cas_n, we = t->sd_we_n; int ba = t->sd_ba, a = t->sd_a;
    if (!cs) {
        int c = (ras << 2) | (cas << 1) | we;
        if (c == 3) { if (init_st < 4) err("ACT before init"); if (now - bank_close[ba] < 0) err("ACT too early"); if (bank_open[ba]) err("ACT open bank"); if (now - act_t[ba] < 4) err("tRC"); act_t[ba] = now; bank_open[ba] = true; act_row[ba] = a; }
        else if (c == 5 || c == 4) {
            if (!bank_open[ba]) err("RD/WR closed bank"); if (now - act_t[ba] < T_RCD) err("tRCD");
            int col = a & 0xFF; bool ap = (a >> 10) & 1; uint32_t idx = ((uint32_t)ba << 19) | ((uint32_t)act_row[ba] << 8) | col;
            if (c == 5) { rds.push_back({now + CL, mem[idx]}); if (ap) bank_close[ba] = now + 1 + T_RP - 1 + 1; }   // BL=1。SDRAM クロック逆相の構成: 登録の 3 クロック後に取り込む
            else err("unexpected write");
            if (ap) bank_open[ba] = false;
        } else if (c == 2) { if (a & 0x400) { if (init_st == 0) init_st = 1; for (int i = 0; i < 4; i++) bank_open[i] = false; } }
        else if (c == 1) { for (int i = 0; i < 4; i++) if (bank_open[i]) err("REF open bank"); if (init_st == 1) init_st = 2; else if (init_st == 2) init_st = 3; if (last_cmd_ref >= 0 && now - last_cmd_ref < T_RFC) err("tRFC"); last_cmd_ref = now; }
        else if (c == 0) { if (init_st != 3) err("MRS order"); if (a != 0x20) err("MRS value"); init_st = 4; }
    }
    uint32_t dq = 0xDEADBEEF; for (size_t i = 0; i < rds.size();) { if (rds[i].due == now) { dq = rds[i].data; rds.erase(rds.begin() + i); } else i++; }
    t->sd_dq_i = dq;
}
static double pacc = 0; static int pclk_n = 0;
static void tick_sys() { model_step(); t->clk = 1; t->eval(); t->clk = 0; t->eval(); now++; }
// 1 システム・クロックごとに pclk を比率 25.2/54 で進める。pclk の各立ち上がり後に観測してよい
static bool pclk_step_pending = false;
static uint32_t rnd = 777; static uint32_t rr() { rnd = rnd * 1664525u + 1013904223u; return rnd >> 8; }
static uint32_t vram[65536];
static int pal_[8], bk_, m400_, pg_; static int gad_; static int a0_;
static int gmodel(int x, int y) {   // y = 0..399
    int row = m400_ ? y : y / 2; int ix = (gad_ + row * 80 + x / 8) & 0x7FFF; uint32_t w = vram[((m400_ ? ((pg_ * 0x4000) & 0x38000) : pg_ * 0x4000) + ix) & 0xFFFF];
    int bt = 7 - (x % 8); int da = ((w >> bt) & 1) | (((w >> (8 + bt)) & 1) << 1) | (((w >> (16 + bt)) & 1) << 2); return pal_[da & bk_] & 15;
}
static int run_cfg(const char* name, int m400, int pg, int gad, int bk, int a0, int fill_text) {
    m400_ = m400; pg_ = pg; gad_ = gad; bk_ = bk; a0_ = a0;
    for (int i = 0; i < 8; i++) pal_[i] = rr() & 15;
    t->gvd_ad = gad; t->gopt = (m400 ? 0x40 : 0) | (pg << 3) | bk; t->a0 = a0; uint32_t pw = 0; for (int i = 0; i < 8; i++) pw |= (uint32_t)pal_[i] << (4 * i); t->pal = pw;
    auto r = t->rootp;
    for (int i = 0; i < 2048; i++) { r->gfx_test_top__DOT__cvc[i] = fill_text ? (rr() % 4 == 0 ? 0 : 0x41 + rr() % 26) : 0; r->gfx_test_top__DOT__cva[i] = fill_text ? (rr() & 0x3F) : 0; }
    // 試験 1 回 = 4 フレーム待ち、最後の 1 フレームで比較
    long bad = 0, tot = 0; int fs = 0; long guard = 0; int lastfs = 0;
    while (guard < 20000000) {
        guard++;
        tick_sys(); pacc += 25.2 / 54.0;
        while (pacc >= 1.0) {
            pacc -= 1.0; t->pclk = 1; t->eval(); t->pclk = 0; t->eval();
            if (t->frame_start) { fs++; }
            if (fs >= 3) {
                int hx = r->gfx_test_top__DOT__video__DOT__hx, vy = r->gfx_test_top__DOT__video__DOT__vy;
                int px = hx - 1 - 16; int y = vy - 40;      // rgbi は hx の 1 クロック後に見える
                if (hx >= 1 && px >= 0 && px < 640 && y >= 0 && y < 400) {
                    int rt = (a0 & 3) ? r->gfx_test_top__DOT__video__DOT__rgbi_t : 0; int exp = rt ? rt : (((a0 >> 2) & 3) ? gmodel(px, y) : 0);
                    int got = r->gfx_test_top__DOT__video__DOT__rgbi; tot++; if (got != exp) { bad++; if (bad < 6) printf("  mismatch x=%d y=%d got %x exp %x (text %x)\n", px, y, got, exp, rt); }
                }
            }
            if (fs >= 4) goto done;
        }
    }
done:
    printf("%-34s pixels %ld mismatches %ld\n", name, tot, bad); (void)lastfs; (void)pclk_n; (void)pclk_step_pending;
    return bad != 0 || tot < 200000;
}
int main(int argc, char** argv) {
    Verilated::commandArgs(argc, argv); t = new Vgfx_test_top;
    for (auto& x : mem) x = 0x5A5A5A5A;
    for (int i = 0; i < 65536; i++) { vram[i] = rr() & 0xFFFFFF; mem[((0x180000 + i * 4) >> 2 & 0xFF) | ((((0x180000 + i * 4) >> 10) & 0x7FF) << 8) | ((((0x180000 + i * 4) >> 21) & 3) << 19)] = vram[i]; }
    t->rst_n = 0; t->ank_we = 0; t->r1 = 40; t->r6 = 25; t->r10 = t->r11 = t->r12 = t->r13 = t->r14 = t->r15 = 0; t->e0b5 = 0; t->pclk = 0; t->clk = 0;
    for (int i = 0; i < 5; i++) tick_sys(); t->rst_n = 1;
    long g = 0; while (!t->ready && g++ < 100000) tick_sys();
    // ANK ROM（疑似ランダム）
    for (int i = 0; i < 4096; i++) { t->ank_we = 1; t->ank_wa = i; t->ank_wd = rr() & 0xFF; tick_sys(); } t->ank_we = 0;
    int bad = 0;
    bad |= run_cfg("gfx only, 200 line, ad=0, pg0", 0, 0, 0, 7, 0x0C, 0);
    bad |= run_cfg("gfx only, 200 line, ad=0x123, pg2", 0, 2, 0x123, 7, 0x0C, 0);
    bad |= run_cfg("gfx only, 400 line, ad=0x7FF9, mask 5", 1, 3, 0x7FF9, 5, 0x0C, 0);
    bad |= run_cfg("gfx only, 400 line, ad=0, pg2 (2nd screen)", 1, 2, 0, 7, 0x0C, 0);
    bad |= run_cfg("gfx only, 400 line, ad=0x10, pg1 (= 1st screen)", 1, 1, 0x10, 7, 0x0C, 0);
    bad |= run_cfg("text+gfx priority (a0=0x0F)", 0, 1, 0x0007, 7, 0x0F, 1);
    bad |= run_cfg("text only (a0=0x03)", 0, 1, 0x0007, 7, 0x03, 1);
    bad |= run_cfg("none (a0=0)", 1, 0, 0x0001, 7, 0x00, 1);
    printf("SDRAM model errors: %d\n", errs); bad |= errs != 0;
    puts(bad ? "GFX FAIL" : "GFX PASS"); return bad;
}
