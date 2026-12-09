// kanji_addr_probe_v0.1.cpp  版: 0.1  作成: 2026-12-06
// 目的: サブ ROM(subsys.rom)の漢字アドレス変換ルーチン($E831)を参照 CPU コア(Fm11gtk の Sim09)で
//       実行し、JIS コードごとに $AFF4/$AFF5 へ書かれる 16 ビット値 D を出力する。
// 使い方: kanji_addr_probe subsys.rom > out.txt   (出力: "JIS D" を 16 進で 1 行ずつ)
// ROM は著作権物なので本リポジトリには含めない。実行時に引数で渡すこと。
// ビルド: 同梱の Makefile ターゲット、または
//   g++ -O2 -std=gnu++17 -fpermissive -w -I<Fm11gtk>/src -o kanji_addr_probe kanji_addr_probe_v0.1.cpp <Fm11gtk>/src/Sim09.cpp
#include "Sim09.h"
#include <stdio.h>
#include <string.h>

class Probe : public CSim09 {
public:
    BYTE mem[65536];
    int wr_n = 0; BYTE wr_v[2]; bool done = false;
    BYTE GetMemByte(WORD a) override { return mem[a]; }
    void SetMemByte(WORD a, BYTE d) override {
        if (a == 0xAFF4) { wr_v[0] = d; wr_n = 1; }
        else if (a == 0xAFF5) { wr_v[1] = d; wr_n = 2; done = true; }
        else if (a < 0xB000) mem[a] = d;   // RAM/IO 領域のみ書ける。ROM($B000-)は書けない
    }
};

int main(int argc, char **argv) {
    if (argc < 2) { fprintf(stderr, "usage: %s subsys.rom\n", argv[0]); return 2; }
    static Probe p;
    p.Cpu6309 = 0;                      // サブ CPU は MC6809(拡張命令なし)
    memset(p.mem, 0, sizeof p.mem);
    FILE *f = fopen(argv[1], "rb");
    if (!f) { perror("rom"); return 2; }
    if (fread(p.mem + 0xC000, 1, 0x4000, f) != 0x4000) { fprintf(stderr, "ROM size must be 16384\n"); return 2; }
    fclose(f);
    int ncode = 0;
    for (int hi = 0x21; hi <= 0x7E; hi++) {
        for (int lo = 0x21; lo <= 0x7E; lo++) {
            p.SimRESET();
            p.regs.r.w.PC = 0xE831;
            p.regs.r.w.S  = 0x7F00;
            p.regs.r.w.U  = 0x6000;
            p.regs.r.w.X  = (hi << 8) | lo;
            p.regs.DP     = 0;
            // 戻り番地 $FFF0 を積む(RTS で $FFF0 へ戻る)
            p.regs.r.w.S -= 2; p.mem[p.regs.r.w.S] = 0xFF; p.mem[p.regs.r.w.S + 1] = 0xF0;
            p.wr_n = 0; p.done = false;
            for (int step = 0; step < 4000 && !p.done && p.regs.r.w.PC != 0xFFF0; step++) p.SimONE();
            if (p.done) printf("%04X %02X%02X\n", (hi << 8) | lo, p.wr_v[0], p.wr_v[1]);
            else        printf("%04X ----\n", (hi << 8) | lo);
            ncode++;
        }
    }
    fprintf(stderr, "%d codes\n", ncode);
    return 0;
}
