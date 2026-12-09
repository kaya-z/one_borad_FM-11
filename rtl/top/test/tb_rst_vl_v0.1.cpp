// tb_rst_vl_v0.1.cpp  版: 0.1  作成: 2026-12-10  ライセンス: MIT
// 外部リセット（rst_n）を CPU 実行中に入れたとき、メイン CPU がリセットを取り込み、リセット・ベクタ（$FFFE/$FFFF、ローダ ROM）を読んで
// その番地から再開することを確かめる（fm11_main_top v0.28 の修正の確認）。リセットの長さ 10 / 1,000 / 100,000 クロックで各 1 回。
// 合格条件: (1) リセット直前の PC がベクタの値と異なる（試験として意味があること）、(2) 解除後 20,000 クロック以内に $FFFE の読み出しがある、
// (3) その後 PC がベクタの値になる。SD カードは無し（MISO=1）。ローダはカード無しのエラー処理を走る（CPU が動いていればよい）。
#include "Vfm11_main_top.h"
#include "Vfm11_main_top___024root.h"
#include "verilated.h"
#include <cstdio>
static Vfm11_main_top* t;
static void tick() { t->clk = 1; t->eval(); t->pclk = !t->pclk; t->clk = 0; t->eval(); }
int main(int argc, char** argv) {
    Verilated::commandArgs(argc, argv);
    t = new Vfm11_main_top; auto r = t->rootp;
    t->rst_n = 0; t->dip = 0xBF; t->kbd_rx = 1; t->rs_rxd = 1; t->miso = 1; t->ld_sel = 0; t->ld_we = 0; t->ld_addr = 0; t->ld_din = 0; t->sd_dq_i = 0; t->pclk = 0;
    for (int i = 0; i < 10; i++) tick();
    t->rst_n = 1;
    const int vec = (r->fm11_main_top__DOT__lrom[0xFFE] << 8) | r->fm11_main_top__DOT__lrom[0xFFF];
    printf("reset vector (lrom $FFFE) = %04X\n", vec);
    // 電源投入後の最初の起動もベクタから始まること
    int fails = 0; const long lens[3] = {10, 1000, 100000};
    for (int k = 0; k < 4; k++) {
        if (k > 0) {   // 走らせてから外部リセット
            for (long i = 0; i < 300000 + 77777 * k; i++) tick();
            int pc0 = t->cpu_pc; printf("case %d: PC before reset = %04X, reset length %ld clocks\n", k, pc0, lens[k - 1]);
            if (pc0 == vec) { printf("  NOTE: PC equals vector (test not meaningful)\n"); fails++; }
            t->rst_n = 0; for (long i = 0; i < lens[k - 1]; i++) tick(); t->rst_n = 1;
        }
        long fe = -1, pv = -1;
        for (long i = 0; i < 20000 && pv < 0; i++) {
            tick();
            if (fe < 0 && r->fm11_main_top__DOT__vma && r->fm11_main_top__DOT__rw && r->fm11_main_top__DOT__addr == 0xFFFE) fe = i;
            if (fe >= 0 && t->cpu_pc == vec) pv = i;
        }
        bool ok = fe >= 0 && pv >= 0;
        printf("  %s: $FFFE read at +%ld clocks, PC=%04X at +%ld clocks\n", k == 0 ? "power-on" : "after reset", fe, vec, pv);
        if (!ok) { printf("  FAIL (PC now %04X)\n", t->cpu_pc); fails++; }
    }
    printf(fails ? "RST FAIL\n" : "RST PASS\n");
    delete t; return fails ? 1 : 0;
}
