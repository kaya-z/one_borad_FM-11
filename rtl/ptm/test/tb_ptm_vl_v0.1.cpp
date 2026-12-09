// tb_ptm_vl_v0.1.cpp  版: 0.1  作成: 2026-12-06  ライセンス: MIT  ptm6840 の指向試験（Verilator）。SYSCLK = 54 MHz、C = 19.2 kHz（1 ティック = 2812.5 クロック）。
#include "Vptm6840.h"
#include "verilated.h"
#include <cstdio>
#include <cstdint>
static Vptm6840* t; static long now = 0; static int fails = 0; static long etick_every = 0;
static void tick() { t->e_tick = (etick_every && now % etick_every == 0); t->clk = 1; t->eval(); t->clk = 0; t->eval(); now++; }
static void idle(long n) { for (long i = 0; i < n; i++) tick(); }
static void wr(int rs, int d) { t->rs = rs; t->din = d; t->we = 1; t->re = 0; tick(); t->we = 0; tick(); }
static int rd(int rs) { t->rs = rs; t->re = 1; t->eval(); int v = t->dout; tick(); t->re = 0; tick(); return v; }
static void chk(const char* n, long got, long exp, long tol = 0) { bool ok = labs(got - exp) <= tol; printf("%-34s got %ld exp %ld %s\n", n, got, exp, ok ? "ok" : "FAIL"); if (!ok) fails++; }
static void reset() { t->rst_n = 0; t->we = t->re = 0; t->e_tick = 0; idle(4); t->rst_n = 1; idle(2); etick_every = 0; }
int main(int argc, char** argv) {
    Verilated::commandArgs(argc, argv); t = new Vptm6840;
    // T1: ブート ROM と同じ初期化（CR2=1, CR1=$80, ラッチ=9）→ O1 約 960 Hz
    reset(); wr(1, 0x01); wr(0, 0x80); wr(2, 0x00); wr(3, 0x09);
    long tg[8]; int n = 0; int p = t->o & 1; for (long c = 0; c < 400000 && n < 8; c++) { tick(); int q = t->o & 1; if (q != p) { tg[n++] = now; p = q; } }
    chk("T1 O1 toggle interval (clk)", tg[5] - tg[4], 28125, 2); chk("T1 O1 period (clk)", tg[6] - tg[4], 56250, 3);
    // T2: IRQ とフラグのクリア手順（連続、割り込み許可）
    reset(); wr(1, 0x01); wr(0, 0xC0); wr(2, 0x00); wr(3, 0x02);
    idle(3 * 2813 + 50); chk("T2 irq after timeout", t->irq, 1); chk("T2 status", rd(1), 0x81);
    rd(2); chk("T2 counter read w/ status clears", t->irq, 0); idle(3 * 2813 + 50); chk("T2 irq again", t->irq, 1);
    rd(2); chk("T2 counter read w/o status keeps", t->irq, 1); rd(1); rd(3); chk("T2 status+LSB read clears", t->irq, 0);
    // T3: 単発（CR1 = $A0 = 出力許可 + bit5）: 時間切れ 1 回で停止
    reset(); wr(1, 0x01); wr(0, 0xA0); wr(2, 0x00); wr(3, 0x01);
    idle(4 * 2813); int s1 = rd(1); rd(2); idle(10 * 2813); chk("T3 single-shot flag set once", s1 & 1, 1); chk("T3 no second timeout", rd(1) & 1, 0); chk("T3 output low", t->o & 1, 0);
    // T4: 8 ビット × 2（CR1 = $84）、ラッチ = $0203 → 12 ティックごと
    reset(); wr(1, 0x01); wr(0, 0x84); wr(2, 0x02); wr(3, 0x03);
    long tt[6]; n = 0; p = t->o & 1; for (long c = 0; c < 600000 && n < 5; c++) { tick(); int q = t->o & 1; if (q != p) { tt[n++] = now; p = q; } }
    chk("T4 8-bit mode timeout interval", tt[3] - tt[2], 12 * 2812.5, 3);
    // T5: E クロック（CR1 = $82）、ラッチ = 4 → 5 E ティックごと（E = 27 クロック）
    reset(); etick_every = 27; wr(1, 0x01); wr(0, 0x82); wr(2, 0x00); wr(3, 0x04);
    n = 0; p = t->o & 1; for (long c = 0; c < 20000 && n < 5; c++) { tick(); int q = t->o & 1; if (q != p) { tt[n++] = now; p = q; } }
    chk("T5 E-clock interval", tt[3] - tt[2], 5 * 27, 1);
    // T6: リセット保持中は カウンタ = ラッチ。MSB 読み出しで LSB バッファに取り込み
    reset(); wr(2, 0x12); wr(3, 0x34); int m = rd(2); int l = rd(3); chk("T6 MSB", m, 0x12); chk("T6 LSB", l, 0x34);
    // T7: CR3 bit0 = 1（タイマ 3 の外部クロックを 1/8）、ラッチ = 1 → 16 ティックごと（CR2 = 1 のとき $FD38 は CR1。CR3 へは CR2 bit0 = 0 で書く）
    reset(); wr(1, 0x00); wr(0, 0x81); wr(6, 0x00); wr(7, 0x01); wr(1, 0x01); wr(0, 0x00);
    n = 0; p = t->o & 4; for (long c = 0; c < 900000 && n < 5; c++) { tick(); int q = t->o & 4; if (q != p) { tt[n++] = now; p = q; } }
    chk("T7 timer3 /8 interval", tt[3] - tt[2], 16 * 2812.5, 4);
    printf(fails ? "PTM FAIL (%d)\n" : "PTM PASS\n", fails); return fails != 0;
}
