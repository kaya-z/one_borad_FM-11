// tb_sdram_vl_v0.5.cpp  版: 0.5（v0.4 から: DQ の駆動の検査を追加。(a) READ コマンドから FPGA の OE オンまでの最小間隔、(b) OE オフから次の READ までの最小間隔、(c) WR の 1 クロック前から 1 クロック後まで OE が 1 でデータが変わらないこと（sdram_ctrl v0.6 の仕様）。間隔の要件の導出は docs/FM11AD2P_sdram_timing_verify_v0.1.md）
// tb_sdram_vl_v0.4.cpp  版: 0.4（v0.3 から: モデルを BL=1・READ 連続クロック・逆相クロックの取り込み（3 クロック）に変更。MRS 0x20）
// tb_sdram_vl_v0.3.cpp  版: 0.3（v0.2 から: モデルを BL=8 読み（MRS 0x223）・書き込み単発に変更、映像ポートを 8 ワード・バースト検査に変更）
// tb_sdram_vl_v0.2.cpp  版: 0.2（v0.1 から: 32 ビット VRAM ポート g_*（プレーン別書き込み）と映像読み出し v_* を追加）
// tb_sdram_vl_v0.1.cpp  版: 0.1  作成: 2026-12-06  ライセンス: MIT
// SDRAM コマンド単位の模型（初期化手順・tRCD・tRP/tRC・リフレッシュ間隔・CL を検査）+ ランダム試験。
#include "Vsdram_tb_top.h"
#include "verilated.h"
#include <cstdio>
#include <cstdlib>
#include <cstdint>
#include <vector>
static Vsdram_tb_top* t;
static const int CL = 2, T_RCD = 2, T_RP = 2, T_RFC = 5;
static std::vector<uint32_t> mem(1 << 21);          // 2M x 32
static long now = 0; static int errs = 0;
// モデルの状態
static int init_st = 0;                              // 0: 未、1: PRE 済み、2: REF1、3: REF2、4: MRS 済み
static long last_ref = -1, last_cmd_ref = -1, last_pre_all = -1, last_mrs = -1;
static long act_t[4] = {-1000, -1000, -1000, -1000}; static bool bank_open[4]; static long bank_close[4] = {-1000, -1000, -1000, -1000};
static int act_row[4]; static long max_ref_gap = 0; static long ref_cnt = 0;
struct Rd { long due; uint32_t data; }; static std::vector<Rd> rds;
static void err(const char* m) { if (errs < 20) printf("MODEL ERROR @%ld: %s\n", now, m); errs++; }
static uint32_t dq_next = 0;
// v0.5: DQ 駆動の検査（時刻 now は、前のクロックで登録された出力を見ている）
static long last_rd = -1000, last_oe_off = -1000, min_rd_oe = 1000000, min_oe_rd = 1000000, n_wr_chk = 0; static int oe_p = 0; static int wr_pend = 0; static uint32_t wr_d = 0;
static int oe_h[3]; static uint32_t dq_h[3];
static void model_step() {
    if (!t->rst_n) return;
    { int oe = t->sd_dq_oe; int c4 = t->sd_cs_n ? 7 : ((t->sd_ras_n << 2) | (t->sd_cas_n << 1) | t->sd_we_n);
      oe_h[0] = oe_h[1]; oe_h[1] = oe_h[2]; oe_h[2] = oe; dq_h[0] = dq_h[1]; dq_h[1] = dq_h[2]; dq_h[2] = t->sd_dq_o;
      if (oe && !oe_p) { long g = now - last_rd; if (g < min_rd_oe) min_rd_oe = g; }
      if (!oe && oe_p) last_oe_off = now;
      if (c4 == 5) { long g = now - last_oe_off; if (oe) g = 0; if (g < min_oe_rd) min_oe_rd = g; last_rd = now; }
      if (wr_pend) { wr_pend = 0; n_wr_chk++; if (!(oe_h[0] && oe_h[1] && oe_h[2]) || dq_h[0] != dq_h[1] || dq_h[1] != dq_h[2]) err("WR: OE/data not held from 1 clock before to 1 clock after"); }
      if (c4 == 4) wr_pend = 1;
      oe_p = oe; }
    int cs = t->sd_cs_n, ras = t->sd_ras_n, cas = t->sd_cas_n, we = t->sd_we_n;
    int ba = t->sd_ba, a = t->sd_a;
    if (!cs) {
        int c = (ras << 2) | (cas << 1) | we;           // NOP=7 ACT=3 RD=5 WR=4 PRE=2 REF=1 MRS=0
        if (c == 3) {                                    // ACT
            if (init_st < 4) err("ACT before init done");
            if (now - bank_close[ba] < 0) err("ACT too early after AP");
            if (bank_open[ba]) err("ACT to open bank");
            if (now - act_t[ba] < 4) err("tRC");
            act_t[ba] = now; bank_open[ba] = true; act_row[ba] = a;
        } else if (c == 5 || c == 4) {                  // RD / WR
            if (!bank_open[ba]) err("RD/WR to closed bank");
            if (now - act_t[ba] < T_RCD) err("tRCD");
            int col = a & 0xFF; bool ap = (a >> 10) & 1;
            uint32_t idx = ((uint32_t)ba << 19) | ((uint32_t)act_row[ba] << 8) | col;
            if (c == 5) { rds.push_back({now + CL, mem[idx]}); if (ap) bank_close[ba] = now + 1 + T_RP - 1 + 1; }   // BL=1。SDRAM クロック逆相の構成: 登録の 3 クロック後に取り込む   // BL=8（シーケンシャル）。保守的: 次の ACT はバースト後 tRP + 2
            else {
                uint32_t d = t->sd_dq_o, m = mem[idx];
                if (!t->sd_dq_oe) err("WR without dq_oe");
                for (int i = 0; i < 4; i++) if (!((t->sd_dqm >> i) & 1)) m = (m & ~(0xFFu << (8 * i))) | (d & (0xFFu << (8 * i)));
                mem[idx] = m; bank_close[ba] = now + 1 + 2 + T_RP;   // データ 1 + tWR 2 + tRP
            }
            if (ap) bank_open[ba] = false;
        } else if (c == 2) {                              // PRE
            if (a & 0x400) { last_pre_all = now; if (init_st == 0) init_st = 1; for (int i = 0; i < 4; i++) bank_open[i] = false; }
        } else if (c == 1) {                              // REF
            for (int i = 0; i < 4; i++) if (bank_open[i]) err("REF with open bank");
            if (init_st == 1) init_st = 2; else if (init_st == 2) init_st = 3;
            if (last_cmd_ref >= 0 && now - last_cmd_ref < T_RFC) err("tRFC");
            if (init_st >= 4 && last_ref >= 0) { long g = now - last_ref; if (g > max_ref_gap) max_ref_gap = g; }
            last_ref = now; last_cmd_ref = now; ref_cnt++;
        } else if (c == 0) {                              // MRS
            if (init_st != 3) err("MRS out of order");
            if (a != 0x20) err("mode register value");
            init_st = 4; last_mrs = now;
        }
    }
    // 読み出しデータ: 期日のクロックの後に有効
    dq_next = 0xDEADBEEF;
    for (size_t i = 0; i < rds.size();) { if (rds[i].due == now) { dq_next = rds[i].data; rds.erase(rds.begin() + i); } else i++; }
    t->sd_dq_i = dq_next;
}
static void tick() { model_step(); t->clk = 1; t->eval(); t->clk = 0; t->eval(); now++; }
static uint32_t rnd = 12345; static uint32_t rr() { rnd = rnd * 1664525u + 1013904223u; return rnd >> 8; }
int main(int argc, char** argv) {
    Verilated::commandArgs(argc, argv);
    t = new Vsdram_tb_top;
    for (auto& x : mem) x = 0x5A5A5A5A;
    t->rst_n = 0; t->m_req = 0; t->rq_req = 0; t->w_we = 0; t->m_we = 0; t->m_addr = 0; t->m_wdata = 0; t->rq_a = 0; t->g_req = 0; t->v_req = 0; t->w_sel = 0; t->w_addr = 0; t->w_data = 0;
    for (int i = 0; i < 5; i++) tick();
    t->rst_n = 1;
    long guard = 0; while (!t->ready && guard++ < 100000) tick();
    printf("ready after %ld clocks, init_st=%d\n", now, init_st);
    // 影メモリ（バイト単位。アドレスは SDRAM のバイト・アドレス）
    static uint8_t sh[1 << 23]; for (long i = 0; i < (1 << 23); i++) sh[i] = 0x5A;
    // ---- 段階 1: ローダ書き込み（sel 1,2,3,5。ランダムな間隔 >= 12 クロック）----
    int nw = 6000; for (int i = 0; i < nw; i++) {
        int sels[4] = {1, 2, 3, 5}; int s = sels[rr() % 4]; uint32_t ad; uint32_t x;
        if (s == 1) { ad = rr() & 0xFFF; x = 0x100000 + ad; } else if (s == 2) { ad = rr() & 0x3FFF; x = 0x104000 + ad; }
        else if (s == 3) { ad = rr() & 0x3FFFF; x = 0x140000 + ad; } else { ad = rr() & 0x3FFFF; x = ad; }
        uint8_t d = rr();
        t->w_we = 1; t->w_sel = s; t->w_addr = ad; t->w_data = d; sh[x] = d; tick(); t->w_we = 0;
        int gap = 10 + rr() % 8; for (int k = 0; k < gap; k++) tick();
    }
    for (int k = 0; k < 40; k++) tick();
    printf("loader writes done, overrun=%d\n", t->w_overrun);
    // ---- 段階 1b: VRAM 上半分（ワード 0x8000-0xFFFF）を g ポートで埋める（3 バイト/ワード、プレーン別）----
    static uint32_t vsh[65536]; for (auto& x : vsh) x = 0x5A5A5A;
    for (int i = 0; i < 4000; i++) {
        uint32_t wa = 0x8000 + (rr() & 0x7FFF); uint32_t d = rr() & 0xFFFFFF; int be = rr() & 7; if (i < 8) be = 7;
        t->g_req = 1; t->g_we = 1; t->g_wa = wa; t->g_be = be; t->g_wd = d; tick(); t->g_req = 0;
        uint32_t m = 0; for (int k = 0; k < 3; k++) if ((be >> k) & 1) m |= 0xFFu << (8 * k); vsh[wa] = (vsh[wa] & ~m) | (d & m);
        long to = 0; while (!t->g_ack && to++ < 100) tick(); if (!t->g_ack) { puts("g write timeout"); return 1; } tick();
    }
    // ---- 段階 2: メイン（読み書き）+ サブ ROM 読み出し + ローダ書き込みを同時に ----
    long n_main = 0, n_sub = 0, bad = 0, n_w = 0;
    int m_state = 0; uint32_t m_a = 0; bool m_wr = false; uint8_t m_d = 0; long m_wait = 0;
    int rq_state = 0; uint32_t rq_a = 0; long rq_wait = 0;
    int g_state = 0, v_state = 0; uint32_t g_a = 0, v_a = 0; bool g_wr = false; uint32_t g_d = 0; int g_be = 0; int v_cnt = 0; long g_wait = 0, v_wait = 0, n_g = 0, n_v = 0, bad_gv = 0;
    long lim = 400000; long wnext = 30;
    for (long c = 0; c < lim; c++) {
        // メイン
        if (m_state == 0) { if (--m_wait <= 0) {
            m_wr = rr() & 1; m_a = (rr() & 0x3FF) | ((rr() & 3) << 18); m_d = rr(); t->m_req = 1; t->m_we = m_wr; t->m_addr = m_a; t->m_wdata = m_d; m_state = 1; } }
        else if (t->m_ack) {
            if (m_wr) sh[m_a] = m_d; else if (t->m_rdata != sh[m_a]) { bad++; if (bad < 10) printf("main mismatch a=%05x got %02x exp %02x\n", m_a, t->m_rdata, sh[m_a]); }
            n_main++; t->m_req = 0; m_state = 0; m_wait = 45 + rr() % 50; }
        // サブ VRAM（下半分、書き読み）と映像読み出し（上半分）
        t->g_req = 0; t->v_req = 0;
        if (g_state == 0) { if (--g_wait <= 0) { g_wr = rr() & 1; g_a = rr() & 0x7FFF; g_d = rr() & 0xFFFFFF; g_be = rr() & 7; t->g_req = 1; t->g_we = g_wr; t->g_wa = g_a; t->g_be = g_be; t->g_wd = g_d; g_state = 1; } }
        else if (t->g_ack) {
            if (g_wr) { uint32_t m = 0; for (int k = 0; k < 3; k++) if ((g_be >> k) & 1) m |= 0xFFu << (8 * k); vsh[g_a] = (vsh[g_a] & ~m) | (g_d & m); }
            else if (t->g_rd != vsh[g_a]) { bad_gv++; if (bad_gv < 5) printf("g read mismatch wa=%04x got %06x exp %06x\n", g_a, t->g_rd, vsh[g_a]); }
            n_g++; g_state = 0; g_wait = 80 + rr() % 60; }
        if (t->v_valid && v_state == 1) { uint32_t e = vsh[(v_a & ~7u) + v_cnt]; if (t->v_rd != e) { bad_gv++; if (bad_gv < 5) printf("v read mismatch wa=%04x+%d got %06x exp %06x\n", v_a & ~7u, v_cnt, t->v_rd, e); } v_cnt++; }
        if (v_state == 0) { if (--v_wait <= 0) { v_cnt = 0; v_a = 0x8000 + (rr() & 0x7FFF); t->v_req = 1; t->v_wa = v_a; v_state = 1; } }
        else if (t->v_ack) { if (v_cnt != 8) { bad_gv++; printf("v burst beats %d\n", v_cnt); } n_v++; v_state = 0; v_wait = 40 + rr() % 30; }
        // サブ ROM（読みのみ。要求 1 件ずつ）。先頭 20 クロックの間隔を取る
        t->rq_req = 0;
        if (rq_state == 0) { if (--rq_wait <= 0) { uint32_t r = rr(); rq_a = (r & 1) ? (0x4000 | (r >> 1 & 0x3FFF)) : ((r >> 1) & 0xFFF); t->rq_req = 1; t->rq_a = rq_a; rq_state = 1; } }
        else if (t->rq_ack) {
            uint8_t e = sh[0x100000 + rq_a]; if (t->rq_d != e) { bad++; if (bad < 10) printf("sub mismatch a=%04x got %02x exp %02x\n", rq_a, t->rq_d, e); }
            n_sub++; rq_state = 0; rq_wait = 45 + rr() % 40; }
        // ローダ書き込み（ROM 領域の別アドレス = 0x140000 側。サブ ROM の検査対象と衝突しない）
        t->w_we = 0;
        if (--wnext <= 0) { uint32_t ad = rr() & 0x3FFFF; uint8_t d = rr(); t->w_we = 1; t->w_sel = 3; t->w_addr = ad; t->w_data = d; sh[0x140000 + ad] = d; n_w++; wnext = 100 + rr() % 40; }
        tick();
    }
    printf("main %ld, sub %ld, loader %ld, mismatches %ld, overrun %d; vram g %ld v %ld mismatches %ld\n", n_main, n_sub, n_w, bad, t->w_overrun, n_g, n_v, bad_gv);
    bad += bad_gv;
    printf("refreshes %ld, max gap %ld clocks, model errors %d\n", ref_cnt, max_ref_gap, errs);
    printf("DQ drive: min READ->OE on %ld clocks (need >= 4), min OE off->READ %ld clocks (need >= 1), WR hold checks %ld\n", min_rd_oe, min_oe_rd, n_wr_chk);
    if (min_rd_oe < 4 || min_oe_rd < 1 || n_wr_chk == 0) { puts("DQ DRIVE CHECK FAIL"); errs++; }
    // 影メモリ全体と SDRAM 模型の照合（ローダ書き込み領域）
    long vb = 0; for (uint32_t x : {0x100000u, 0x140000u}) for (uint32_t i = 0; i < 0x4000; i++) { uint32_t adr = x + i; uint32_t w = mem[(((adr >> 21) & 3) << 19) | (((adr >> 10) & 0x7FF) << 8) | ((adr >> 2) & 0xFF)]; if (((w >> (8 * (adr & 3))) & 0xFF) != sh[adr]) vb++; }
    printf("final memory mismatches: %ld\n", vb);
    bool ok = !bad && !errs && !t->w_overrun && !vb && n_main > 1000 && n_sub > 1000 && max_ref_gap <= 430;
    puts(ok ? "SDRAM PASS" : "SDRAM FAIL"); return ok ? 0 : 1;
}
