// tb_dec_v0.1.cpp 版0.1 kbd_decode の単体試験（Verilator）
#include "Vkbd_decode.h"
#include <cstdio>
#include <vector>
#include <string>
static Vkbd_decode* t; static std::vector<int> out;
static void tick(){ t->clk=1; t->eval(); if(t->dv) out.push_back(t->dc); t->clk=0; t->eval(); }
static void feed(const std::vector<int>& b, int idle=40){ for(int x: b){ t->rb=x; t->rv=1; tick(); t->rv=0; for(int i=0;i<4;i++) tick(); } for(int i=0;i<idle;i++) tick(); }
static int fails=0;
static void chk(const char* n, std::vector<int> bytes, std::vector<int> exp){ out.clear(); feed(bytes); bool ok = out==exp; if(!ok){ fails++; printf("FAIL %s got:",n); for(int c:out) printf(" %04x",c); puts(""); } else printf("ok %s\n",n); }
int main(int argc,char**argv){ t=new Vkbd_decode; t->rst_n=0; t->rv=0; tick(); tick(); t->rst_n=1; tick();
 chk("ascii",{'A','b','\r'},{0x41,0x62,0x0D});
 chk("del",{0x7F},{0x0008});
 chk("hi-drop",{0xA6},{});
 chk("esc-alone",{0x1B},{0x1B});
 chk("up",{0x1B,'[','A'},{0x0116});
 chk("down",{0x1B,'[','B'},{0x0117});
 chk("right",{0x1B,'[','C'},{0x0119});
 chk("left",{0x1B,'[','D'},{0x0118});
 chk("shift-up",{0x1B,'[','1',';','2','A'},{0x0136});
 chk("ctrl-right",{0x1B,'[','1',';','5','C'},{0x0159});
 chk("ins",{0x1B,'[','2','~'},{0x0110});
 chk("del-key",{0x1B,'[','3','~'},{0x0114});
 chk("home",{0x1B,'[','H'},{0x0115});
 chk("end",{0x1B,'[','4','~'},{0x0112});
 chk("pgup",{0x1B,'[','5','~'},{0x0111});
 chk("pgdn",{0x1B,'[','6','~'},{0x0113});
 chk("f1-ss3",{0x1B,'O','P'},{0x0101});
 chk("f4-ss3",{0x1B,'O','S'},{0x0104});
 chk("f5",{0x1B,'[','1','5','~'},{0x0105});
 chk("f10",{0x1B,'[','2','1','~'},{0x010A});
 chk("f12",{0x1B,'[','2','4','~'},{0x010C});
 chk("raw-break",{0xFE,0x02,0x01},{0x0201});
 chk("raw-grph",{0xFE,0x01,0x15},{0x0115});
 chk("esc+x",{0x1B,'x'},{0x1B,'x'});
 chk("unknown-csi",{0x1B,'[','Z','A'},{0x41});
 chk("mix",{'a',0x1B,'[','A','b'},{0x61,0x0116,0x62});
 puts(fails? "DEC FAIL":"DEC PASS"); return fails!=0; }
