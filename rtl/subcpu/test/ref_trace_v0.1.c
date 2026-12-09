/* ref_trace_v0.1.c  版: 0.1  作成: 2026-12-06  ライセンス: MIT
 * RTL-sim の C モデル(読み取り専用で参照)を走らせ、バスサイクルごとのトレースを出す。Verilog の tb_v0.1.v と同じ書式。
 * ビルド: cc -O1 -I<RTL-sim>/rtl -o ref_trace ref_trace_v0.1.c <RTL-sim>/rtl/mc6809.c <RTL-sim>/rtl/mc6809_ucode.c
 * 使い方: ref_trace prog.hex サイクル数 [pins.hex [ROM 下限(16進)]]   pins: 1 行 1 サイクル、bit0 irq_n bit1 firq_n bit2 nmi_n bit3 halt_n bit4 reset_n */
#include "mc6809.h"
#include <stdio.h>
#include <stdlib.h>
static uint8_t mem[65536];
int main(int argc, char **argv) {
  if (argc < 3) return 2;
  FILE *f = fopen(argv[1], "r"); if (!f) return 2;
  for (int i = 0; i < 65536; ++i) { unsigned v; if (fscanf(f, "%x", &v) != 1) return 2; mem[i] = (uint8_t)v; }
  fclose(f);
  int n = atoi(argv[2]);
  unsigned romlo = (argc > 4) ? (unsigned)strtoul(argv[4], 0, 16) : 0x10000;   /* この番地以上は書き込み不可(ROM) */
  static uint8_t pinv[1 << 20]; for (int i = 0; i < n; ++i) pinv[i] = 0x1F;
  if (argc > 3) { FILE *g = fopen(argv[3], "r"); if (!g) return 2; for (int i = 0; i < n; ++i) { unsigned v; if (fscanf(g, "%x", &v) != 1) break; pinv[i] = (uint8_t)v; } fclose(g); }
  McPins pins; mc_pins_init(&pins);
  McCpu c; mc_cpu_init(&c, &pins);
  for (int i = 0; i < n; ++i) {
    const McCore *q = mc_cpu_q(&c);
    pins.irq_n = pinv[i] & 1; pins.firq_n = (pinv[i] >> 1) & 1; pins.nmi_n = (pinv[i] >> 2) & 1; pins.halt_n = (pinv[i] >> 3) & 1; pins.reset_n = (pinv[i] >> 4) & 1;
    if (!q->rw && q->addr < romlo) mem[q->addr] = q->dout;
    pins.din = q->rw ? mem[q->addr] : q->dout;
    c.mod.eval(&c, RTL_EFALL); c.mod.commit(&c);
    q = mc_cpu_q(&c);
    printf("%04x %d %02x %d %d %d %d %02x %02x %02x %02x %04x %04x %04x %04x %04x %04x\n", q->addr, q->rw, q->dout, q->vma, q->lic,
           q->ba, q->bs, q->a, q->b, q->dp, q->cc, q->x, q->y, q->u, q->s, q->pc, q->upc);
  }
  return 0;
}
