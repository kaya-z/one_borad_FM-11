// tb_dbg_v0.1.cpp 版0.1: dbg_pc_tx を WIN=10, DIV=4 で動かし、UART 出力を復号して期待文字列と比較
#include "Vdbg_pc_tx.h"
#include <cstdio>
#include <string>
int main(){ Vdbg_pc_tx*t=new Vdbg_pc_tx; std::string s; t->rst_n=0; t->clk=0; t->mpc=0x5140; t->spc=0xCAB3; t->flg=0xB0; t->eval();
 auto tick=[&](){t->clk=1;t->eval();t->clk=0;t->eval();}; for(int i=0;i<4;i++)tick(); t->rst_n=1;
 int st=0,cnt=0,bit=0; unsigned sh=0; int prev=1;
 for(long n=0;n<30000;n++){ if(n==500)t->mpc=0x5163; if(n==600)t->mpc=0x5140; tick(); int tx=t->tx;
  if(st==0){ if(prev&&!tx){st=1;cnt=7;bit=0;sh=0;} } else if(--cnt==0){ cnt=5; if(st==1){ if(bit<8){sh|=tx<<bit;bit++;} else {s+=char(sh);st=0;} } }
  prev=tx; }
 printf("%s",s.c_str()); bool ok = s.find("M5140-5163 S:CAB3-CAB3 F:B0\r\n")!=std::string::npos; puts(ok?"DBG PASS":"DBG FAIL"); return !ok; }
