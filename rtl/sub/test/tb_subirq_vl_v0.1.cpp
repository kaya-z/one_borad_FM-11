// tb_subirq_vl_v0.1.cpp  版: 0.1  作成: 2026-12-14  ライセンス: MIT
// fm11_sub の割り込みの立つ・消える条件の試験（サブ ROM = subirq_v0.1.asm）。根拠: App note PDF 226/227（I/O 表）、PDF 252（$FD04・$FD05 の回路）、PDF 261（*SIRQ・*SFIRQ の回路）。
// 使い方: Vfm11_sub <rom.bin（$C000-$FFFF の 16 KB）>
#include <cstdio>
#include <cstdlib>
#include "Vfm11_sub.h"
static Vfm11_sub* t; static unsigned char rom[16384]; static long now = 0; static int fails = 0, pend = 0, pa = 0;
static void tick() {
    t->clk = 0; t->vclk = 0; t->eval();
    if (pend && --pend == 0) { t->rq_ack = 1; t->rq_d = (pa & 0x4000) ? rom[pa & 0x3FFF] : 0xFF; } else t->rq_ack = 0;
    t->clk = 1; t->vclk = 1; t->eval();
    if (t->rq_req) { pend = 3; pa = t->rq_a; }
    if (t->g_req) t->g_ack = 1; else t->g_ack = 0;
    now++;
}
static void idle(long n) { for (long i = 0; i < n; i++) tick(); }
static int sh(int a) { t->sh_a = a; t->eval(); return t->sh_rd; }
static void shw(int a, int d) { t->sh_a = a; t->sh_wd = d; t->sh_we = 1; tick(); t->sh_we = 0; tick(); }
static void mwr(int a, int d) { t->m_a = a; t->m_d = d; t->m_we = 1; tick(); t->m_we = 0; tick(); }
static int mrd(int a) { t->m_a = a; t->eval(); int v = t->m_q; t->m_re = 1; tick(); t->m_re = 0; tick(); return v; }
static void chk(const char* n, long got, long exp) { bool ok = got == exp; printf("%-52s got %ld exp %ld %s\n", n, got, exp, ok ? "ok" : "NG"); if (!ok) fails++; }
static void cmd(int c) { int d = sh(0x0F); shw(0x00, c); for (int i = 0; i < 200000 && sh(0x0F) == d; i++) tick(); idle(2000); }
int main(int argc, char** argv) {
    FILE* f = fopen(argc > 1 ? argv[1] : "rom.bin", "rb"); if (!f || fread(rom, 1, 16384, f) != 16384) { printf("rom?\n"); return 2; } fclose(f);
    t = new Vfm11_sub; t->rst_n = 0; t->m_we = t->m_re = 0; t->sh_we = 0; t->k_v = 0; t->k_e4set = 0; t->brk_set = 0; t->tr_frz = 0; t->lw_we = 0; t->mode400 = 0;
    idle(10); t->rst_n = 1;
    for (int i = 0; i < 0x20; i++) shw(i, 0);
    idle(20000);   // 起動（andcc まで）
    // ---- 1. リセット直後: Ack ON、アテンションなし ----
    cmd(1); chk("1 reset: $AFF3 bit7 = Ack ON", sh(0x01) >> 7, 1); chk("1 reset: $FD04 = 0, FIRQ = 0", mrd(0x04) | t->main_firq, 0);
    // ---- 2. アテンション（$AFE7 の読み出し）→ $FD04 の読み出しでは消えない → 書き込みで消える ----
    cmd(2); chk("2 $AFE7 read: main_firq", t->main_firq, 1); chk("2 $FD04 bit0", mrd(0x04) & 1, 1);
    chk("2 $FD04 read again keeps bit0", mrd(0x04) & 1, 1); cmd(1); chk("2 $AFF3 = Ack OFF", sh(0x01) >> 7, 0);
    chk("2 $AFF3 read does not change $FD04", mrd(0x04) & 1, 1);
    mwr(0x04, 0); chk("2 $FD04 write clears", mrd(0x04) | t->main_firq, 0); cmd(1); chk("2 $AFF3 = Ack ON after ack", sh(0x01) >> 7, 1);
    cmd(1); chk("2 $AFF3 read (Ack ON) raises nothing", mrd(0x04) | t->main_firq, 0);
    // ---- 3. アテンション（$AFE7 への書き込み）----
    cmd(3); chk("3 $AFE7 write: $FD04 bit0", mrd(0x04) & 1, 1); mwr(0x04, 0); chk("3 cleared", t->main_firq, 0);
    // ---- 4. キャンセル IRQ: bit6 の 1 → 0 で立ち、$AFE5 で消える ----
    int n0 = sh(0x10);
    mwr(0x05, 0x40); idle(20000); chk("4 bit6=1 only: no IRQ yet", sh(0x10) - n0, 0);
    mwr(0x05, 0x00); idle(20000); chk("4 bit6 1->0: one IRQ", sh(0x10) - n0, 1);
    idle(20000); chk("4 cleared by $AFE5 (no repeat)", sh(0x10) - n0, 1);
    mwr(0x05, 0x40); mwr(0x05, 0x40); mwr(0x05, 0x00); idle(20000); chk("4 $40,$40,$00: one more IRQ", sh(0x10) - n0, 2);
    // ---- 5. HALT 中のキャンセル（F-BASIC: $C0 → $80）: 保持され、HALT 解除後に受け付ける ----
    mwr(0x05, 0xC0); idle(5000); mwr(0x05, 0x80); idle(20000); chk("5 halted: IRQ not yet taken", sh(0x10) - n0, 2);
    mwr(0x05, 0x00); idle(20000); chk("5 after halt release: IRQ taken", sh(0x10) - n0, 3);
    // ---- 6. FIRQ: キー（k_e4set）で立ち、$AFE4 の読み出しで消える。$AFE4 への書き込みでは立たない ----
    int f0 = sh(0x11);
    t->k_e4set = 1; tick(); t->k_e4set = 0; idle(20000); chk("6 key FIRQ taken once", sh(0x11) - f0, 1); chk("6 $AFE4 read value bit0", sh(0x13) & 1, 1); chk("6 e4b0 cleared", t->e4b0, 0);
    cmd(4); idle(20000); chk("6 write $AFE4 = $01: no FIRQ", sh(0x11) - f0, 1);
    // ---- 7. Break: 押している間（BRK_CLKS）立ち、読み出しでは消えない ----
    t->brk_set = 1; tick(); t->brk_set = 0; tick(); chk("7 break: $FD04 bit1", (mrd(0x04) >> 1) & 1, 1); chk("7 read keeps bit1", (mrd(0x04) >> 1) & 1, 1);
    idle(25000); chk("7 released after BRK_CLKS", (mrd(0x04) >> 1) & 1, 0); chk("7 main_firq off", t->main_firq, 0);
    chk("NMI none (masked: no $AFE0 write)", sh(0x12), 0);
    printf(fails ? "SUBIRQ NG %d\n" : "SUBIRQ PASS\n", fails);
    return fails != 0;
}
