// tb_sub_trace_v0.1.cpp  版: 0.1  作成: 2026-12-11  ライセンス: MIT
// sub_trace v0.1 の単体試験。ce を 4 クロックごとに出し、200 件目の後に PC を $0051 へ落として暴走を模擬する。
// 確認: (1) 凍結は trig の 8 件後 (2) 凍結後に tr_wp から読むと古い順 (3) trig の件が末尾から 9 件目 (4) 凍結後は記録しない (5) rst_n で再開 (6) リセット中・armed 前は trig を出さない (7) tr_frz で凍結
#include <cstdio>
#include <cstdlib>
#include "Vsub_trace.h"
static Vsub_trace* t; static int ck = 0;
static void tick() { t->clk = 0; t->eval(); t->clk = 1; t->eval(); ck++; }
static int fails = 0;
#define CHECK(c, ...) do { if (!(c)) { printf("FAIL: "); printf(__VA_ARGS__); printf("\n"); fails++; } } while (0)
static unsigned rd(int a) { t->tr_a = a; tick(); tick(); return t->tr_q; }
// 1 件進める: addr = n、データ = n の下位 8 ビット
static void cycle(int n, int pc) { t->pc = pc; t->addr = n & 0xFFFF; t->rw = 1; t->vma = 1; t->din = n & 0xFF; t->dout = 0; t->pf = (n & 1); t->ce = 1; tick(); t->ce = 0; for (int i = 0; i < 3; i++) tick(); }
int main() {
    t = new Vsub_trace; t->rst_n = 0; t->ce = 0; t->cpu_rst_n = 0; t->tr_frz = 0; t->tr_a = 0; t->pc = 0; for (int i = 0; i < 4; i++) tick();
    t->rst_n = 1; t->cpu_rst_n = 1;
    // (6) armed 前: PC = 0 でも trig は出ない（凍結しない）
    for (int n = 0; n < 5; n++) cycle(n, 0x0000);
    // 通常動作 200 件（PC >= $8000）
    for (int n = 5; n < 205; n++) cycle(n, 0x9000 + (n & 0xFF));
    // 暴走: 以降 PC = $0051
    int n = 205; for (; n < 205 + 20; n++) cycle(n, 0x0051);
    // 凍結後（trig = 205 件目、その後 8 件 = 205..213）は記録されない
    unsigned wp = t->tr_wp;
    unsigned first = rd(wp), last = rd((wp + 127) & 127), trg = rd((wp + 127 - 8) & 127);
    printf("wp=%u 最古=%08X 最新=%08X 末尾から9件目=%08X\n", wp, first, last, trg);
    CHECK(((last >> 8) & 0xFFFF) == 213, "最新の addr は 213（trig 後 8 件目）: %u", (last >> 8) & 0xFFFF);
    CHECK(((first >> 8) & 0xFFFF) == 213 - 127, "最古の addr は 86: %u", (first >> 8) & 0xFFFF);
    CHECK((trg >> 28 & 1) == 1 && ((trg >> 8) & 0xFFFF) == 205, "trig の件は addr 205: %08X", trg);
    int ntrig = 0; for (int i = 0; i < 128; i++) { unsigned e = rd((wp + i) & 127); ntrig += (e >> 28) & 1; CHECK(((e >> 8) & 0xFFFF) == 86 + i, "古い順 %d: %08X", i, e); CHECK((e & 0xFF) == ((86 + i) & 0xFF), "data %d", i); CHECK(((e >> 29) & 1) == (unsigned)((86 + i) & 1), "pf %d", i); CHECK((e >> 31) == 1 && ((e >> 30) & 1) == 1, "rw/vma %d", i); CHECK(((e >> 24) & 15) == 0 || ((e >> 24) & 15) == 0, "gap"); }
    CHECK(ntrig == 1, "trig は 1 件だけ: %d", ntrig);
    // (5) rst_n で再開
    t->rst_n = 0; tick(); tick(); t->rst_n = 1; for (int i = 0; i < 3; i++) cycle(1000 + i, 0x9000);
    CHECK(t->tr_wp == 3, "再開後 wp=3: %u", t->tr_wp);
    // (7) tr_frz
    t->tr_frz = 1; tick(); t->tr_frz = 0; unsigned w0 = t->tr_wp; for (int i = 0; i < 5; i++) cycle(2000 + i, 0x9000); CHECK(t->tr_wp == w0, "tr_frz 後は記録しない");
    // (6b) cpu_rst_n = 0 の間は armed が解除され、trig しない
    t->rst_n = 0; tick(); tick(); t->rst_n = 1; cycle(1, 0x9000); t->cpu_rst_n = 0; for (int i = 0; i < 3; i++) cycle(2 + i, 0x0000); t->cpu_rst_n = 1; for (int i = 0; i < 20; i++) cycle(10 + i, 0x0000);
    CHECK(t->tr_wp == 1 + 3 + 20 || t->tr_wp == 24, "リセット後の PC=0 では凍結しない: wp=%u", t->tr_wp);
    printf(fails ? "NG: %d 件\n" : "OK: 全項目\n", fails);
    return fails != 0;
}
