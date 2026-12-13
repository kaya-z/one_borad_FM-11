// tb_dbg_stall_v0.1.cpp  版: 0.1  作成: 2026-12-13  ライセンス: MIT
// dbg_pc_tx がデバッグ行を出し続けるかの試験。乱数でダンプ要求（画面 / 行バッファ / 追跡）を出し、
// 2^24 クロックごとの窓のそれぞれで、送信が 118 文字以上あることを確認する（止まらないこと）。
#include "Vdbg_pc_tx.h"
#include "Vdbg_pc_tx___024root.h"
#include "verilated.h"
#include <cstdio>
#include <cstdlib>
int main(int argc, char **argv) {
    Verilated::commandArgs(argc, argv); Vdbg_pc_tx *t = new Vdbg_pc_tx; srand(1);
    t->rst_n = 0; t->clk = 0; t->tr_req = t->gb_req = t->scr_req = 0; t->scr_cols = 80; t->scr_rows = 25; t->scr_start = 0; t->scr_d = 0x41; t->gb_d = 0x123456; t->tr_q = 0xDEADBEEF; t->tr_wp = 5;
    t->mpc = 0x1234; t->spc = 0x9ABC; t->flg = 0x30; t->ex = 0; t->ex2 = 0; for (int i = 0; i < 3; i++) t->ex3[i] = 0; t->ex4 = 0;
    for (int i = 0; i < 10; i++) { t->clk = 0; t->eval(); t->clk = 1; t->eval(); }
    t->rst_n = 1;
    const long W = 1L << 24, NW = 12; long chars = 0, win = 0, bad = 0; int prev_start = 0;
    for (long c = 0; c < W * NW; c++) {
        t->clk = 0; t->eval(); t->clk = 1; t->eval();
        int s = t->rootp->dbg_pc_tx__DOT__start; if (s && !prev_start) chars++; prev_start = s;
        t->tr_req = t->gb_req = t->scr_req = 0;
        if ((rand() & 0x3FFFF) == 0) { int k = rand() % 3; if (k == 0) t->scr_req = 1; else if (k == 1) t->gb_req = 1; else t->tr_req = 1; }
        if (c % 4096 == 0) { t->mpc = rand(); t->spc = rand(); }
        if (((c + 1) % W) == 0) { printf("window %ld: %ld chars%s\n", win, chars, chars < 118 ? "  <-- STALL" : ""); if (chars < 118) bad++; chars = 0; win++; }
    }
    printf("%s\n", bad ? "DBG STALL FAIL" : "DBG NO-STALL PASS"); return bad != 0;
}
