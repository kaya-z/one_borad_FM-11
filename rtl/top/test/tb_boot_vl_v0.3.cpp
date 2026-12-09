// tb_boot_vl_v0.3.cpp  版: 0.3（v0.2 から: サブ ROM を SDRAM 模型（遅延 SRQ_LAT クロック）に置き換え）/ 旧 0.2（v0.1 から: サブ ROM の読み込み +SUBE= +SUB=、サブの状態表示、PCLOG2 = サブ PC のページ初通過ログ）
// tb_boot_vl_v0.1.cpp  版: 0.1  作成: 2026-12-06  ライセンス: MIT
// ブート試験の Verilator 版（tb_boot_v0.1.v と同じ内容）。fm11_main_top + 1 MB メモリ・モデル + SDHC カード・モデル。
// 実行: rtl/subcpu で（ucode hex を相対パスで読むため）  ./Vfm11_main_top +ROM=boot6809.rom +FD=fb2hd00.img
#include "Vfm11_main_top.h"
#include "Vfm11_main_top___024root.h"
#include "verilated.h"
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <vector>
#include <string>
static Vfm11_main_top* t;
static std::vector<uint8_t> memv(1 << 20, 0), card(4 << 20, 0xEE), rq;
static uint8_t srom[32768]; static int srq_cnt = 0; static int srq_pend = 0; static int srq_addr = 0; static int srq_lat = 12; static long srq_n = 0;
static void tick_hi() {
    t->clk = 1; t->eval();
    t->rq_ack = 0;
    if (srq_pend && --srq_cnt == 0) { t->rq_d = srom[srq_addr & 0x7FFF]; t->rq_ack = 1; srq_pend = 0; }
    if (t->rq_req && !srq_pend) { srq_pend = 1; srq_cnt = srq_lat; srq_addr = t->rq_a; srq_n++; }
}
static void tick_lo() { t->clk = 0; t->eval(); }
// ---- SD カード・モデル ----
static int nbits = 0, mst = 0, cb = 0, waddr = 0, wi = 0, acmd41 = 0; static size_t rq_rd = 0;
static uint8_t rxs = 0, obyte = 0xFF, miso_r = 1; static int cmdn = 0; static uint32_t carg = 0; static bool idle_state = true;
static void push(uint8_t b) { rq.push_back(b); }
static void exec_cmd() {
    switch (cmdn) {
    case 0: idle_state = true; push(0xFF); push(0xFF); push(1); break;
    case 8: push(0xFF); push(0xFF); push(1); push(0); push(0); push(1); push(0xAA); break;
    case 55: push(0xFF); push(0xFF); push(idle_state ? 1 : 0); break;
    case 41: push(0xFF); push(0xFF); acmd41++; if (acmd41 < 4) push(1); else { idle_state = false; push(0); } break;
    case 58: push(0xFF); push(0xFF); push(0); push(0xC0); push(0xFF); push(0x80); push(0); break;
    case 17: push(0xFF); push(0xFF); push(0); push(0xFF); push(0xFF); push(0xFE);
             for (int j = 0; j < 512; j++) push(card[(size_t)carg * 512 + j]); push(0xAA); push(0xBB); break;
    case 24: push(0xFF); push(0xFF); push(0); waddr = carg * 512; mst = 2; break;
    default: push(0xFF); push(0xFF); push(4); break;
    }
}
static void rx_byte(uint8_t b) {
    switch (mst) {
    case 0: if ((b >> 6) == 1) { cmdn = b & 63; carg = 0; cb = 0; mst = 1; } break;
    case 1: if (cb < 4) carg = (carg << 8) | b; cb++; if (cb == 5) { mst = 0; exec_cmd(); } break;
    case 2: if (b == 0xFE) { mst = 3; wi = 0; } break;
    case 3: card[waddr + wi] = b; wi++; if (wi == 512) { mst = 4; wi = 0; } break;
    case 4: wi++; if (wi == 2) { push(5); for (int i = 0; i < 6; i++) push(0); push(0xFF); mst = 0; } break;
    }
}
static void ldw(int a, int d) {
    t->ld_sel = 1; t->ld_we = 1; t->ld_addr = a; t->ld_din = d; tick_hi(); tick_lo(); tick_hi(); tick_lo(); t->ld_sel = 0; t->ld_we = 0; tick_hi(); tick_lo();
}
int main(int argc, char** argv) {
    Verilated::commandArgs(argc, argv);
    std::string romf = "boot6809.rom", fdf = "fb2hd00.img";
    for (int i = 1; i < argc; i++) { if (!strncmp(argv[i], "+ROM=", 5)) romf = argv[i] + 5; if (!strncmp(argv[i], "+FD=", 4)) fdf = argv[i] + 4; }
    t = new Vfm11_main_top;
    for (int i = 1; i < argc; i++) {
        if (!strncmp(argv[i], "+SUBE=", 6)) { FILE* g = fopen(argv[i] + 6, "rb"); static uint8_t b[4096]; if (g && fread(b, 1, 4096, g) == 4096) for (int k = 0; k < 4096; k++) srom[k] = b[k]; if (g) fclose(g); else puts("SUBE open error"); }
        if (!strncmp(argv[i], "+SUB=", 5)) { FILE* g = fopen(argv[i] + 5, "rb"); static uint8_t b[16384]; if (g && fread(b, 1, 16384, g) == 16384) for (int k = 0; k < 16384; k++) srom[0x4000 + k] = b[k]; if (g) fclose(g); else puts("SUB open error"); }
    }
    FILE* f = fopen(romf.c_str(), "rb"); if (!f) { puts("ROM open error"); return 2; }
    uint8_t rom[4096] = {0}; fread(rom, 1, 4096, f); fclose(f);
    for (int i = 0; i < 4096; i++) t->rootp->fm11_main_top__DOT__bootrom[i] = rom[i];
    static uint8_t img[1021696]; f = fopen(fdf.c_str(), "rb"); if (!f) { puts("FD open error"); return 2; } fread(img, 1, sizeof img, f); fclose(f);
    const int FD0LBA = 100; memcpy(&card[FD0LBA * 512], img, sizeof img);
    t->rst_n = 0; t->dip = 0xBF; t->miso = 1; t->mem_ack = 0; t->mem_rdata = 0; t->ld_sel = 0; t->ld_we = 0; t->ld_addr = 0; t->ld_din = 0;
    for (int i = 0; i < 10; i++) { tick_hi(); tick_lo(); }
    t->rst_n = 1; for (int i = 0; i < 4; i++) { tick_hi(); tick_lo(); }
    ldw(0x49, 0); ldw(0x40, 0); ldw(0x41, 0); ldw(0x42, 0); ldw(0x43, 0); ldw(0x44, FD0LBA >> 8); ldw(0x45, FD0LBA & 255);
    ldw(0x46, 0x07); ldw(0x47, 0xCC); ldw(0x48, 0); ldw(0x70, 1); ldw(0x81, 1);
    int mc = 0; long tt = 0; const long TMAX = getenv("TMAX") ? atol(getenv("TMAX")) : 400000000;
    uint8_t sck_p = t->sck, cs_p = t->cs_n;
    while (t->cpu_pc != 0x0400 && tt < TMAX && !t->cpu_unimpl) {
        // 立ち上がり前の出力でメモリ・モデルの次入力を決める
        uint8_t ack_n = 0, rd_n = t->mem_rdata; bool wr = false; uint32_t wa = t->mem_addr; uint8_t wd = t->mem_wdata;
        if (t->mem_req && !t->mem_ack) { mc++; if (mc == 3) { mc = 0; ack_n = 1; if (t->mem_we) wr = true; else rd_n = memv[t->mem_addr]; } }
        uint8_t mosi_pre = t->mosi;
        tick_hi();
        if (wr) memv[wa] = wd;
        t->mem_ack = ack_n; t->mem_rdata = rd_n;
        // SPI イベント
        uint8_t sck = t->sck, cs = t->cs_n;
        if (!cs && cs_p) { nbits = 0; obyte = 0xFF; miso_r = 1; }
        if (!cs && sck && !sck_p) { rxs = (rxs << 1) | mosi_pre; nbits++; if (nbits == 8) rx_byte(rxs); }
        if (!cs && !sck && sck_p) {
            if (nbits == 8) { nbits = 0; if (rq_rd < rq.size()) obyte = rq[rq_rd++]; else obyte = 0xFF; miso_r = obyte >> 7; }
            else miso_r = (obyte >> (7 - nbits)) & 1;
        }
        sck_p = sck; cs_p = cs; t->miso = cs ? 1 : miso_r;
        tick_lo(); tt++;
        if (getenv("REGLOG") && t->cpu_pc >= 0x51e7 && t->cpu_pc < 0x5219) { static int n2 = 0; if (n2++ < 1) { auto r = t->rootp; printf("ERRPC=%04x X=%04x Y=%04x A=%02x B=%02x\n", t->cpu_pc, r->fm11_main_top__DOT__o_x, r->fm11_main_top__DOT__o_y, r->fm11_main_top__DOT__o_a, r->fm11_main_top__DOT__o_b); } }
        if (getenv("PCLOG2")) { static bool seen2[1024]; int pg = t->sub_pc >> 6; if (!seen2[pg]) { seen2[pg] = true; printf("%ld sub pg %04x\n", tt, t->sub_pc); } }
        if (getenv("PCLOG")) { static bool seen[1024]; int pg = t->cpu_pc >> 6; if (!seen[pg]) { seen[pg] = true; printf("%ld pg %04x\n", tt, t->cpu_pc); } }
        if (tt % 10000000 == 0) { printf("t=%ld pc=%04x\n", tt, t->cpu_pc); fflush(stdout); }
    }
    printf("stopped: t=%ld pc=%04x unimpl=%d\n", tt, t->cpu_pc, t->cpu_unimpl);
    int ok = 1; for (int k = 0; k < 128; k++) if (memv[0x400 + k] != img[k]) ok = 0;
    printf("IPL at $0400 matches image[0..127]: %d   first bytes %02x %02x %02x %02x\n", ok, memv[0x400], memv[0x401], memv[0x402], memv[0x403]);
    printf("shram[$FC80..]:"); for (int i = 0x80; i < 0xC0; i++) printf(" %02x", t->rootp->fm11_main_top__DOT__shram[i]); puts("");
    { auto r = t->rootp; printf("sub: pc=%04x unimpl=%d busy_f=%d fd04=%02x fx05=%02x nmi_mask=%d beep=%d\n", t->sub_pc, t->sub_unimpl, r->fm11_main_top__DOT__sub__DOT__busy_f, r->fm11_main_top__DOT__sub__DOT__fd04, r->fm11_main_top__DOT__sub__DOT__fx05, r->fm11_main_top__DOT__sub__DOT__nmi_mask, t->beep);
      printf("shared RAM:"); for (int i = 0; i < 128; i++) { printf(" %02x", r->fm11_main_top__DOT__sub__DOT__shr[i]); } puts(""); }
    puts(t->cpu_pc == 0x0400 && ok ? "BOOT PASS" : "BOOT FAIL");
    delete t; return 0;
}
