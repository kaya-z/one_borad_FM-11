// tb_io_vl_v0.2.cpp 版0.2（v0.1 から: inj（サブ ROM 起動時のキーコード 0x0050 投入）の試験を先頭に追加）
// tb_io_vl_v0.1.cpp  版: 0.1  作成: 2026-12-06  キーボード/i8251 単体試験（Verilator）
#include "Vio_test_top.h"
#include "verilated.h"
#include <cstdio>
static Vio_test_top *t; static int fails = 0; static long cyc = 0;
static int kv_cnt = 0, e4_cnt = 0, brk_cnt = 0; static int last_ec = -1, last_ed = -1;
static void tick() {
    t->clk = 0; t->eval(); t->clk = 1; t->eval(); cyc++;
    if (t->k_v) { kv_cnt++; last_ec = t->k_ec; last_ed = t->k_ed; }
    if (t->k_e4set) { e4_cnt++; t->e4b0 = 1; }     // サブ側の $AFE4 bit0 を模型化
    if (t->brk_set) brk_cnt++;
}
static void run(int n) { while (n--) tick(); }
#define CHECK(c, ...) do { if (!(c)) { fails++; printf("FAIL: "); printf(__VA_ARGS__); printf("\n"); } else { printf("ok: "); printf(__VA_ARGS__); printf("\n"); } } while (0)
static void send(int b) {   // kbd_rx へ 8N1、1 ビット = 10 クロック
    t->kbd_rx = 0; run(10);
    for (int i = 0; i < 8; i++) { t->kbd_rx = (b >> i) & 1; run(10); }
    t->kbd_rx = 1; run(20);
}
static void pulse_ed() { t->ed_rd = 1; tick(); t->ed_rd = 0; run(6); }
static void pulse_fd01() { t->fd01_rd = 1; tick(); t->fd01_rd = 0; run(6); }
static void sw(int a0, int v) { t->s_cs = 1; t->s_a0 = a0; t->s_we = 1; t->s_din = v; tick(); t->s_cs = 0; t->s_we = 0; run(2); }
static int sr(int a0) { t->s_cs = 1; t->s_a0 = a0; t->s_re = 1; t->eval(); int v = t->s_dout; tick(); t->s_cs = 0; t->s_re = 0; run(2); return v; }
int main(int argc, char **argv) {
    Verilated::commandArgs(argc, argv); t = new Vio_test_top;
    t->rst_n = 0; t->kbd_rx = 1; t->main_mode = 0; t->e4b0 = 0; t->ed_rd = 0; t->fd01_rd = 0; t->inj = 0; t->s_cs = 0; t->s_a0 = 0; t->s_we = 0; t->s_re = 0; t->s_din = 0; t->loop = 1; t->ext_rx = 1;
    run(10); t->rst_n = 1; run(10);
    // ---- 起動時キーコード 0x0050 の投入 ----
    t->inj = 1; tick(); t->inj = 0; run(6000);
    CHECK(kv_cnt == 1 && last_ec == 0x00 && last_ed == 0x50 && e4_cnt == 1, "inj: 0x0050 delivered to sub (kv=%d ec=%02x ed=%02x e4set=%d)", kv_cnt, last_ec, last_ed, e4_cnt);
    kv_cnt = 0; e4_cnt = 0; t->e4b0 = 0;   // サブが $AFE4 を読んだ想定
    // ---- キーボード: サブ経路 ----
    send(0x41); send(0x00); send(0x7F); send(0x80); send(0x03); send(0x1C);
    run(6000);   // 周期評価が 1 回以上走る
    CHECK(kv_cnt == 1 && last_ec == 0 && last_ed == 0x41 && e4_cnt == 1, "sub: first key 0x41 delivered (kv=%d ec=%02x ed=%02x e4set=%d)", kv_cnt, last_ec, last_ed, e4_cnt);
    run(6000);
    CHECK(kv_cnt == 1, "sub: no second delivery while $AFE4 bit0 = 1 (kv=%d)", kv_cnt);
    t->e4b0 = 0; pulse_ed();
    CHECK(kv_cnt == 2 && last_ed == 0x00, "sub: Ctrl+@ (0x0000) after $AFED read (kv=%d ed=%02x)", kv_cnt, last_ed);
    t->e4b0 = 0; pulse_ed();
    CHECK(kv_cnt == 3 && last_ed == 0x08, "sub: DEL -> BS 0x08 (kv=%d ed=%02x)", kv_cnt, last_ed);
    t->e4b0 = 0; pulse_ed();
    CHECK(kv_cnt == 4 && last_ed == 0x03, "sub: 0x80 dropped, next is Ctrl+C 0x03 (kv=%d ed=%02x)", kv_cnt, last_ed);
    t->e4b0 = 0; pulse_ed();
    CHECK(kv_cnt == 5 && last_ec == 0x02 && last_ed == 0x01 && brk_cnt >= 1, "sub: BREAK byte -> 0x0201, brk_set (ec=%02x ed=%02x brk=%d)", last_ec, last_ed, brk_cnt);
    CHECK(e4_cnt == 4, "sub: BREAK code (bit 0x0200) does not set $AFE4 bit0 (e4set=%d)", e4_cnt);
    // ---- キーボード: メイン直結 ----
    t->main_mode = 1; kv_cnt = 0; send(0x42); send(0x43); run(6000);
    CHECK(t->kbd_irq == 1 && t->d00 == 0xFE && t->d01 == 0x42, "main: key 0x42 -> $FD00=FE $FD01=42 irq (d00=%02x d01=%02x irq=%d)", t->d00, t->d01, t->kbd_irq);
    run(6000); CHECK(kv_cnt == 1, "main: no second delivery before $FD01 read (kv=%d)", kv_cnt);
    pulse_fd01();
    CHECK(t->d01 == 0x43 && t->kbd_irq == 1, "main: $FD01 read clears and fetches next (d01=%02x irq=%d)", t->d01, t->kbd_irq);
    pulse_fd01(); CHECK(t->kbd_irq == 0, "main: irq cleared when FIFO empty (irq=%d)", t->kbd_irq);
    // ---- FIFO 満杯 ----
    t->main_mode = 0; t->e4b0 = 1; kv_cnt = 0;
    for (int i = 0; i < 40; i++) send(0x30 + (i & 15));
    int n = 0; t->e4b0 = 0; kv_cnt = 0; int first = -1, lastv = -1;
    for (int i = 0; i < 40; i++) { int before = kv_cnt; t->e4b0 = 0; pulse_ed(); if (kv_cnt > before) { n++; if (first < 0) first = last_ed; lastv = last_ed; } }
    CHECK(n == 32 && first == 0x30, "FIFO: 32 of 40 kept, extra dropped (n=%d first=%02x last=%02x)", n, first, lastv);
    // ---- i8251 ----
    int st = sr(1);
    CHECK((st & 0x85) == 0x84, "8251: reset status DSR+TxEMPTY (st=%02x)", st);
    sw(1, 0x4E); sw(1, 0x37);   // mode ×16 8N1、cmd TxEN|DTR|RxEN|RTS|ER
    st = sr(1); CHECK((st & 0x07) == 0x05, "8251: after init TxRDY=1 TxEMPTY=1 RxRDY=0 (st=%02x)", st);
    sw(0, 0x5A);
    st = sr(1); CHECK((st & 0x04) == 0x00, "8251: while shifting TxEMPTY=0 (st=%02x)", st);
    run(400); st = sr(1);
    CHECK((st & 0x07) == 0x07, "8251: loopback RxRDY=1 after the frame (st=%02x)", st);
    int d = sr(0); CHECK(d == 0x5A, "8251: loopback data 0x5A (got %02x)", d);
    st = sr(1); CHECK((st & 0x02) == 0, "8251: data read clears RxRDY (st=%02x)", st);
    sw(0, 0x11); run(400); sw(0, 0x22); run(400);
    st = sr(1); CHECK((st & 0x10) == 0x10, "8251: overrun OE=1 when 2nd byte arrives with RxRDY=1 (st=%02x)", st);
    d = sr(0); CHECK(d == 0x11, "8251: first byte kept after overrun (got %02x)", d);
    sw(1, 0x37); st = sr(1); CHECK((st & 0x10) == 0, "8251: ER clears OE (st=%02x)", st);
    CHECK(t->irq_tx == 1, "8251: irq_tx = TxEN & TxRDY");
    sw(1, 0x40); st = sr(1); CHECK(st == 0x84, "8251: IR reset -> status DSR+TxEMPTY (st=%02x)", st);
    sw(1, 0x4E); sw(1, 0x00);   // 再初期化後のコマンド: TxEN=0
    sw(0, 0x77); run(300); st = sr(1); CHECK((st & 0x05) == 0x00, "8251: TxEN=0 keeps the byte pending (st=%02x)", st);
    sw(1, 0x37); run(400); st = sr(1); CHECK((st & 0x03) == 0x03, "8251: setting TxEN sends the pending byte (st=%02x)", st);
    d = sr(0); CHECK(d == 0x77, "8251: pending byte received via loopback (got %02x)", d);
    // パリティ 7E1（偶数）: mode = 0x7A? S2S1=01(1bit) EP=1 PEN=1 L=10(7bit) B=10 → 0x40|0x20|0x10|0x08|0x02 = 0x7A
    sw(1, 0x40); sw(1, 0x7A); sw(1, 0x37); sw(0, 0x55); run(400); st = sr(1);
    d = sr(0); CHECK((st & 0x02) && d == 0x55 && (st & 0x08) == 0, "8251: 7E1 loopback 0x55 with no parity error (st=%02x d=%02x)", st, d);
    printf(fails ? "IO TEST FAIL (%d)\n" : "IO TEST PASS\n", fails);
    delete t; return fails ? 1 : 0;
}
