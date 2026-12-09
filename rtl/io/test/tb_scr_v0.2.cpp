// tb_scr_v0.2.cpp 版0.2（v0.1 に gbuf ダンプ試験を追加）/ 旧 tb_scr_v0.1.cpp 版0.1 dbg_pc_tx v0.5 の画面ダンプ試験: VRAM モデル（80x25、開始アドレス指定）を用意し、scr_req 後の UART 出力を復号して期待画面と比較
#include "Vdbg_pc_tx.h"
#include <cstdio>
#include <string>
static Vdbg_pc_tx* t; static unsigned char vram[2048]; static unsigned char dq=0; static unsigned gbm[256];
static void tick(){ t->clk=1; t->eval(); dq=vram[t->scr_a&0x7FF]; t->scr_d=dq; t->gb_d=gbm[t->gb_a&255]; t->clk=0; t->eval(); }
int main(){
  for(int i=0;i<2048;i++) vram[i]=0x20; const int START=0x0A0; const int COLS=80, ROWS=25;
  for(int r=0;r<ROWS;r++) for(int c=0;c<COLS;c++){ int a=(START+r*COLS+c)&0x7FF; vram[a]=(c<10)?('A'+r%26):(c==10?0x83:0x20); }
  t=new Vdbg_pc_tx; t->rst_n=0; t->scr_req=0; t->gb_req=0; t->scr_cols=COLS; t->scr_rows=ROWS; t->scr_start=START; t->mpc=0;t->spc=0;t->flg=0;t->ex=0;t->ex2=0;for(int i=0;i<3;i++) t->ex3[i]=0; t->scr_d=0;
  for(int i=0;i<4;i++) tick(); t->rst_n=1;
  for(int i=0;i<2000;i++) tick();
  t->scr_req=1; tick(); t->scr_req=0;
  std::string out; int prev=1, cnt=0, state=0, bit=0, v=0; const int DIV=9;   // uart_tx のビット周期 = div+1 = 9 クロックは下で確認
  long maxc=3000000;
  for(long k=0;k<maxc;k++){ tick(); int tx=t->tx;
    if(state==0){ if(prev==1&&tx==0){ state=1; cnt=DIV*3/2; bit=0; v=0; } }
    else { if(--cnt==0){ cnt=DIV; if(bit<8){ v|=tx<<bit; bit++; } else { out+=(char)v; state=0; } } }
    prev=tx; if(out.find("[/SCR]")!=std::string::npos) break; }
  printf("head: [%.60s]\n",out.c_str()); size_t a=out.find("[SCR]"); size_t b=out.find("[/SCR]");
  printf("received %zu bytes, SCR at %zd..%zd\n",out.size(),(ssize_t)a,(ssize_t)b);
  int fails=0; if(a==std::string::npos||b==std::string::npos){ puts("FAIL markers"); puts("DUMP FAIL"); return 1; }
  std::string body=out.substr(a+5+2,b-(a+5+2));   // [SCR] CR LF の後
  int row=0; size_t p=0; while(p<body.size()&&row<ROWS){ size_t e=body.find("\r\n",p); if(e==std::string::npos) break; std::string line=body.substr(p,e-p);
    std::string exp; for(int c=0;c<COLS;c++){ int ch=(c<10)?('A'+row%26):(c==10?'.':' '); exp+=(char)ch; }
    if(line!=exp){ fails++; if(fails<4) printf("row %d mismatch:\n  got [%s]\n  exp [%s]\n",row,line.c_str(),exp.c_str()); }
    p=e+2; row++; }
  printf("rows=%d fails=%d\n",row,fails); if(row!=ROWS) fails++;
  // ---- gbuf ダンプ ----
  for(int i=0;i<256;i++) gbm[i]=(i*0x010203u+0x0A0B0Cu)&0xFFFFFF;
  t->gb_req=1; tick(); t->gb_req=0; out.clear(); prev=1; state=0;
  for(long k=0;k<3000000;k++){ tick(); int tx=t->tx;
    if(state==0){ if(prev==1&&tx==0){ state=1; cnt=DIV*3/2; bit=0; v=0; } }
    else { if(--cnt==0){ cnt=DIV; if(bit<8){ v|=tx<<bit; bit++; } else { out+=(char)v; state=0; } } }
    prev=tx; if(out.find("[/GB]")!=std::string::npos) break; }
  size_t ga=out.find("[GB]"), gb2=out.find("[/GB]"); int gf=0;
  if(ga==std::string::npos||gb2==std::string::npos){ puts("FAIL gb markers"); gf++; } else {
    std::string e; for(int i=0;i<256;i++){ char b[16]; snprintf(b,sizeof b,"%06X%s",gbm[i],(i%8==7)?"\r\n":" "); e+=b; }
    std::string body=out.substr(ga+4+2,gb2-(ga+4+2)); if(body!=e){ gf++; printf("gb mismatch len %zu vs %zu\n",body.size(),e.size()); } }
  printf("gbuf dump fails=%d\n",gf); fails+=gf;
  puts(fails?"DUMP FAIL":"DUMP PASS"); return fails!=0; }
