// tb_i8251_loop_v0.1.cpp  版: 0.1  作成: 2026-12-13  ライセンス: MIT
// i8251 のループバック試験（txd を rxd に接続）。送ったバイトが同じ値で受信され、状態ビットが期待どおりかを見る。
// ビルド: rtl/io/test/run_i8251_loop_vl_v0.1.sh
#include "Vi8251.h"
#include "verilated.h"
#include <cstdio>
static Vi8251 *t; static long cyc = 0;
static void tick() { t->clk = 0; t->eval(); t->clk = 1; t->eval(); cyc++; t->rxd = t->txd; }
static void wr(int a0, int d) { t->cs = 1; t->we = 1; t->re = 0; t->a0 = a0; t->din = d; tick(); t->cs = 0; t->we = 0; tick(); }
static int rd(int a0) { t->cs = 1; t->re = 1; t->we = 0; t->a0 = a0; tick(); int v = t->dout; t->cs = 0; t->re = 0; tick(); return v; }
int main(int argc, char **argv) {
    Verilated::commandArgs(argc, argv); t = new Vi8251; t->rxd = 1; t->cs = t->we = t->re = 0; t->a0 = 0; t->din = 0; t->rst_n = 0; t->div = 5624;
    for (int i = 0; i < 10; i++) tick(); t->rst_n = 1; for (int i = 0; i < 10; i++) tick();
    int bad = 0;
    wr(1, 0x4E); wr(1, 0x37);                       // モード: 8N1 x16、コマンド: TxEN | RxEN | DTR | RTS | エラー・リセット
    printf("stat after init = %02X (DSR|TxEMPTY|TxRDY = 85 expected)\n", rd(1));
    const int pat[] = {0x55, 0xAA, 0x00, 0xFF, 0x31};
    for (int k = 0; k < 5; k++) {
        wr(0, pat[k]);
        long t0 = cyc; while (!(rd(1) & 2) && cyc - t0 < 400000) {}
        int st = rd(1), v = rd(0);
        printf("sent %02X  stat %02X  got %02X  (%ld clocks)%s\n", pat[k], st, v, cyc - t0, v == pat[k] ? "" : "  <-- MISMATCH");
        if (v != pat[k] || !(st & 2)) bad++;
    }
    printf("%s\n", bad ? "I8251 LOOPBACK FAIL" : "I8251 LOOPBACK PASS");
    return bad != 0;
}
