// tb_halt_v0.1.cpp 版0.1: mc6809u の CWAI / SYNC 待ち中の HALT 応答（BA=BS=1）試験（Verilator）
#include "Vmc6809u.h"
#include <cstdio>
#include <cstdint>
static int anyack=0; static Vmc6809u* t; static uint8_t mem[65536]; static int fails=0;
static inline void clkp(){ t->clk=1; t->eval(); t->clk=0; t->eval(); if(t->ba&&t->bs) anyack=1; }
static void cyc(){ t->din = mem[t->addr]; if(!t->rw) mem[t->addr]=t->dout; t->ce=1; clkp(); t->ce=0; int k=0; while(t->busy && k<200){ clkp(); k++; } for(int i=0;i<8;i++) clkp(); }
static void run(const char* name, const uint8_t* prog, int n){
  for(int i=0;i<65536;i++) mem[i]=0xFF; for(int i=0;i<n;i++) mem[0x0100+i]=prog[i]; mem[0xFFFE]=0x01; mem[0xFFFF]=0x00;
  t->reset_n=0; t->irq_n=1; t->firq_n=1; t->nmi_n=1; t->halt_n=1; t->ce=0; for(int i=0;i<6;i++) cyc(); t->reset_n=1;
  for(int i=0;i<40;i++) cyc();            // 待ちに入るまで
  int ack_before = t->ba && t->bs;
  t->halt_n=0; anyack=0; for(int i=0;i<60;i++){ cyc(); } int got=anyack;
  t->halt_n=1; anyack=0; for(int i=0;i<30;i++) cyc(); int rel=!(t->ba&&t->bs);
  printf("%s: ack_before=%d ack_on_halt=%d released=%d\n",name,ack_before,got,rel);
  if(ack_before||!got||!rel){ fails++; printf("FAIL %s\n",name); } }
int main(){ t=new Vmc6809u;
  const uint8_t cwai[]={0x3C,0xEF,0x20,0xFE};   // CWAI #$EF
  const uint8_t sync[]={0x13,0x20,0xFE};         // SYNC
  const uint8_t loop[]={0x12,0x12,0x12,0x12,0x20,0xFA};              // BRA * （通常実行中の HALT も従来どおり）
  run("CWAI",cwai,4); run("SYNC",sync,3); run("NOP-loop",loop,6);
  puts(fails?"HALT FAIL":"HALT PASS"); return fails!=0; }
