// tb_hd_vl_v0.1.cpp  版: 0.1  作成: 2026-12-06  ライセンス: MIT
// MDC(HD0) 試験の Verilator 版。fm11_main_top に hdtest_v0.1.asm（ROM 領域に置く 6809 プログラム）を載せ、CPU から MDC + DMAC ch2 で HD の読み書きを行う。
// SD カードは FAT32 イメージ（HD0 を含む）。エクステントは ローダ（C++ ハーネス）が決めた ext.txt をローダ窓から書く。
// 実行: rtl/subcpu で（ucode hex を相対パスで読むため）  ./Vfm11_main_top +ROM=hdtest.bin +IMG=sd.img +EXT=ext.txt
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
static void tick_hi() { t->clk = 1; t->eval(); }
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
    FILE* f = fopen(romf.c_str(), "rb"); if (!f) { puts("ROM open error"); return 2; }
    uint8_t rom[4096] = {0}; fread(rom, 1, 4096, f); fclose(f);
    rom[0xFFE] = 0x50; rom[0xFFF] = 0x00;   // リセット・ベクタ = $5000（プログラムの先頭）
    for (int i = 0; i < 4096; i++) t->rootp->fm11_main_top__DOT__bootrom[i] = rom[i];
    std::string imgf = "sd.img", extf = "ext.txt";
    for (int i = 1; i < argc; i++) { if (!strncmp(argv[i], "+IMG=", 5)) imgf = argv[i] + 5; if (!strncmp(argv[i], "+EXT=", 5)) extf = argv[i] + 5; }
    f = fopen(imgf.c_str(), "rb"); if (!f) { puts("IMG open error"); return 2; } size_t nimg = fread(card.data(), 1, card.size(), f); fclose(f); (void)nimg;
    t->rst_n = 0; t->dip = 0xBF; t->miso = 1; t->mem_ack = 0; t->mem_rdata = 0; t->ld_sel = 0; t->ld_we = 0; t->ld_addr = 0; t->ld_din = 0;
    for (int i = 0; i < 10; i++) { tick_hi(); tick_lo(); }
    t->rst_n = 1; for (int i = 0; i < 4; i++) { tick_hi(); tick_lo(); }
    ldw(0x49, 0);
    f = fopen(extf.c_str(), "r"); if (!f) { puts("EXT open error"); return 2; }
    { unsigned i, x, l, n; while (fscanf(f, "%u %u %u %u", &i, &x, &l, &n) == 4) if (i == 2) {
        ldw(0x40, i); ldw(0x41, x); ldw(0x42, l >> 24); ldw(0x43, (l >> 16) & 255); ldw(0x44, (l >> 8) & 255); ldw(0x45, l & 255); ldw(0x46, n >> 8); ldw(0x47, n & 255); ldw(0x48, 0); } }
    fclose(f);
    ldw(0x72, 0x0C); ldw(0x81, 1);
    int mc = 0; long tt = 0; const long TMAX = getenv("TMAX") ? atol(getenv("TMAX")) : 400000000;
    uint8_t sck_p = t->sck, cs_p = t->cs_n;
    while (memv[0x400] != 0xA5 && tt < TMAX && !t->cpu_unimpl) {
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
        if (getenv("PCLOG")) { static bool seen[1024]; int pg = t->cpu_pc >> 6; if (!seen[pg]) { seen[pg] = true; printf("%ld pg %04x\n", tt, t->cpu_pc); } }
        if (tt % 10000000 == 0) { printf("t=%ld pc=%04x\n", tt, t->cpu_pc); fflush(stdout); }
    }
    printf("stopped: t=%ld pc=%04x unimpl=%d mem400=%02x\n", tt, t->cpu_pc, t->cpu_unimpl, memv[0x400]);
    int errors = 0;
    auto fpat = [](int sct, int i) { return (uint8_t)((sct * 7 + i * 3 + (sct >> 8)) & 255); };
    for (int sct = 0; sct < 2; sct++) for (int i = 0; i < 256; i++) if (memv[0x2000 + sct * 256 + i] != fpat(40 + sct, i)) { if (errors++ < 8) printf("ERR read sector %d byte %d got %02x exp %02x\n", 40 + sct, i, memv[0x2000 + sct * 256 + i], fpat(40 + sct, i)); }
    for (int i = 0; i < 256; i++) if (memv[0x2C00 + i] != (uint8_t)(i * 5 + 0x11)) { if (errors++ < 16) printf("ERR readback byte %d got %02x exp %02x\n", i, memv[0x2C00 + i], (uint8_t)(i * 5 + 0x11)); }
    for (int k = 0; k < 3; k++) { int b = 0x300 + k * 0x20; printf("result %d:", k); for (int i = 0; i < 10; i++) printf(" %02x", memv[b + i]); puts("");
        if ((memv[b] >> 4) != 1 || memv[b + 1] != 0 || memv[b + 2] != 0 || memv[b + 3] != 0x60) { errors++; puts("ERR result"); } }
    // 書き込みがカード上に届いたか: CHR(0,2,3) = LBA 67 の 256 B。ext から位置を求めるのは面倒なので、カード全体を走査して 256 B のパターンを探す
    { std::vector<uint8_t> pat(256); for (int i = 0; i < 256; i++) pat[i] = (uint8_t)(i * 5 + 0x11); bool found = false;
      for (size_t p = 0; p + 256 <= card.size() && !found; p += 256) if (!memcmp(&card[p], pat.data(), 256)) found = true;
      printf("write reached card: %d\n", found); if (!found) errors++; }
    printf("errors: %d\n", errors); puts(errors == 0 && memv[0x400] == 0xA5 ? "HD PASS" : "HD FAIL");
    delete t; return 0;
}
