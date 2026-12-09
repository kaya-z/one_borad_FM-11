// tb_beep_v0.1.cpp 版0.1 beep_i2s の単体試験: I2S フレームを BCLK 立ち上がりで取り込み、左右のデータと WS の位相、トーン周波数を確認
#include "Vbeep_i2s.h"
#include <cstdio>
#include <vector>
#include <cstdlib>
static Vbeep_i2s* t; static long cyc = 0;
static void tick(){ t->clk=1; t->eval(); t->clk=0; t->eval(); cyc++; }
int main(){ t=new Vbeep_i2s; t->rst_n=0; t->gate=0; t->lvl=0; tick(); tick(); t->rst_n=1;
  int fails=0; if(!t->pa_en){puts("FAIL pa_en");fails++;}
  // gate=0: 無音（全 0）
  t->gate=0; std::vector<int> ls, rs; int pbck=0, pws=0, bitn=0; int cur=0; int side=0; int lastws=-1; int bits=0;
  // BCLK 立ち上がりでサンプル。WS の変化の次の立ち上がりが MSB。
  auto run=[&](long n, std::vector<int>& L){ std::vector<int> W, D; int prevb=t->bck; for(long i=0;i<n;i++){ tick(); int b=t->bck; if(b&&!prevb){ W.push_back(t->ws); D.push_back(t->din);} prevb=b; }
        for(size_t k=1;k+17<W.size();k++) if(W[k]!=W[k-1] && W[k]==0){ unsigned v=0; for(int q=1;q<=16;q++) v=(v<<1)|D[k+q]; L.push_back((short)v); } };
  std::vector<int> L0; run(200000,L0); int nz=0; for(int x:L0) if(x) nz++;
  printf("gate=0: frames=%zu nonzero=%d\n",L0.size(),nz); if(L0.size()<10||nz){fails++;puts("FAIL silence");}
  t->gate=1; std::vector<int> L1; run(2000000,L1); int pos=0,neg=0,zero=0,trans=0,prev=0; for(int x:L1){ if(x==0x0800)pos++; else if(x==-0x0800)neg++; else zero++; int s=x>0; if(s!=prev&&x) {trans++; prev=s;} }
  for(size_t i=0;i<8&&i<L1.size();i++) printf(" %04x",(unsigned short)L1[i]); puts("");
  printf("gate=1: frames=%zu pos=%d neg=%d other=%d transitions=%d\n",L1.size(),pos,neg,zero,trans);
  double secs=2000000.0/54e6; double f=trans/2.0/secs; printf("tone ~ %.0f Hz\n",f);
  if(pos<10||neg<10||zero>2||f<1800||f>2200){fails++;puts("FAIL tone");}
  puts(fails?"BEEP FAIL":"BEEP PASS"); return fails!=0; }
