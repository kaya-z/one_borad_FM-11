// loader_tb_v0.1.cpp  版: 0.1  作成: 2026-12-06  ライセンス: MIT
// ローダ(loader_v0.1.rom)を Sim09（MC6809 モード）で走らせる試験ハーネス。SD カード(SPI)とローダ・モードのレジスタ窓を模擬する。
// 使い方: loader_tb rom.bin sd.img outdir [nocard]   出力: outdir/win0..5.bin, ext.txt, regs.txt, screen.txt
// ビルド: g++ -O2 -std=gnu++17 -fpermissive -w -I<Fm11gtk>/src -o loader_tb loader_tb_v0.1.cpp <Fm11gtk>/src/Sim09.cpp
#include "Sim09.h"
#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#include <vector>
#include <deque>
#include <string>
typedef unsigned int u32;

static u32 crct[256];
static void crcinit(){ for(u32 i=0;i<256;i++){u32 c=i;for(int k=0;k<8;k++)c=(c&1)?(c>>1)^0xEDB88320u:c>>1;crct[i]=c;} }

class TB : public CSim09 {
public:
    BYTE mem[65536];
    std::vector<BYTE> img; bool nocard=false;
    // SD
    bool cs=false; int cmdn=0; BYTE cmd[6]; std::deque<BYTE> q; int acmd_cnt=0; bool app=false;
    BYTE lastrx=0xFF, ctrl=0;
    // streamer
    BYTE dst=0, ah=0, al=0, ch=0, cl=0; u32 ptr=0, crc=0xFFFFFFFF;
    std::vector<BYTE> win[6];
    // extents
    BYTE exfile=0, exidx=0, exl[4], exn[2];
    struct Ex{u32 lba; unsigned ns; bool v;} ex[3][8];
    BYTE cfg[16], ftype[3], status=0, done=0;
    int nblk=0;
    TB(){ memset(mem,0,sizeof mem); memset(cfg,0,sizeof cfg); memset(ftype,0xEE,3); memset(ex,0,sizeof ex);
        int sz[6]={4096,4096,16384,262144,4096,65536}; for(int i=0;i<6;i++) win[i].assign(sz[i],0xAA); }
    void sd_byte(BYTE tx){
        if(nocard||!cs){ lastrx=0xFF; return; }
        BYTE rx=0xFF;
        if(cmdn>0){ cmd[cmdn++]=tx; if(cmdn==6){ cmdn=0; docmd(); } }
        else if((tx&0xC0)==0x40){ cmd[0]=tx; cmdn=1; }
        if(cmdn==0 || true){ if(!q.empty() && !(cmdn>0)){ rx=q.front(); q.pop_front(); } }
        lastrx=rx;
    }
    void docmd(){
        int c=cmd[0]&0x3F; u32 arg=(cmd[1]<<24)|(cmd[2]<<16)|(cmd[3]<<8)|cmd[4];
        q.clear(); q.push_back(0xFF);
        bool wasapp=app; app=false;
        if(c==0){ q.push_back(1); }
        else if(c==8){ q.push_back(1); BYTE r[4]={0,0,1,0xAA}; for(BYTE b:r)q.push_back(b); }
        else if(c==55){ q.push_back(acmd_cnt>=3?0:1); app=true; }
        else if(c==41&&wasapp){ if(!(arg&0x40000000)){q.push_back(1);} else if(++acmd_cnt>=3) q.push_back(0); else q.push_back(1); }
        else if(c==58){ q.push_back(0); BYTE r[4]={0xC0,0xFF,0x80,0}; for(BYTE b:r)q.push_back(b); }
        else if(c==17){
            if((size_t)(arg+1)*512>img.size()){ q.push_back(0x40); return; }
            q.push_back(0); q.push_back(0xFF); q.push_back(0xFE);
            for(int i=0;i<512;i++) q.push_back(img[(size_t)arg*512+i]);
            q.push_back(0x12); q.push_back(0x34); nblk++;
        } else q.push_back(0x04);
    }
    void stream(){
        int cnt=(ch<<8)|cl;
        for(int i=0;i<514;i++){
            BYTE b=0xFF; if(!q.empty()){b=q.front();q.pop_front();}
            if(i>=cnt||i>=512) continue;
            if(dst==6) mem[0x1000+i]=b;
            else if(dst<6){ if(ptr<win[dst].size()) win[dst][ptr]=b; ptr++; crc=crct[(crc^b)&0xFF]^(crc>>8); }
        }
    }
    FILE*lg=nullptr;
    BYTE GetMemByte(WORD a) override { BYTE v=GetMemByte2(a); if(lg&&a>=0xE000&&a<0xE100) fprintf(lg,"R %04X %02X\n",a,v); return v; }
    BYTE GetMemByte2(WORD a){
        if(a>=0xE000&&a<0xE100){
            switch(a){
            case 0xE000: return lastrx;
            case 0xE001: return 0;
            case 0xE020: return 0;
            case 0xE026: case 0xE027: case 0xE028: case 0xE029: { u32 v=~crc; return (v>>(24-8*(a-0xE026)))&0xFF; }
            case 0xE082: return 0;
            case 0xE070: case 0xE071: case 0xE072: return ftype[a-0xE070];
            }
            return 0;
        }
        return mem[a];
    }
    void SetMemByte(WORD a, BYTE d) override { if(lg&&a>=0xE000&&a<0xE100) fprintf(lg,"W %04X %02X\n",a,d); SetMemByte2(a,d); }
    void SetMemByte2(WORD a, BYTE d){
        if(a>=0xE000&&a<0xE100){
            switch(a){
            case 0xE000: sd_byte(d); break;
            case 0xE002: { bool ncs=d&1; if(ncs!=cs){ cmdn=0; q.clear(); } cs=ncs; ctrl=d; } break;
            case 0xE020: if(d&4) ptr=(ah<<8)|al; if(d&2) crc=0xFFFFFFFF; if(d&1) stream(); break;
            case 0xE021: dst=d; break;
            case 0xE022: ah=d; break; case 0xE023: al=d; break;
            case 0xE024: ch=d; break; case 0xE025: cl=d; break;
            case 0xE040: exfile=d; break; case 0xE041: exidx=d; break;
            case 0xE042: case 0xE043: case 0xE044: case 0xE045: exl[a-0xE042]=d; break;
            case 0xE046: case 0xE047: exn[a-0xE046]=d; break;
            case 0xE048: if(exfile<3&&exidx<8){ ex[exfile][exidx]={(u32)((exl[0]<<24)|(exl[1]<<16)|(exl[2]<<8)|exl[3]),(unsigned)((exn[0]<<8)|exn[1]),true}; } break;
            case 0xE049: if(exfile<3) memset(ex[exfile],0,sizeof ex[exfile]); break;
            case 0xE070: case 0xE071: case 0xE072: ftype[a-0xE070]=d; break;
            case 0xE080: status=d; break;
            case 0xE081: done=d; break;
            default: if(a>=0xE060&&a<0xE070) cfg[a-0xE060]=d; }
            return;
        }
        if(a<0x2800) mem[a]=d;
    }
};

int main(int argc,char**argv){
    if(argc<4){fprintf(stderr,"usage\n");return 2;}
    crcinit();
    static TB t; t.Cpu6309=0;
    FILE*f=fopen(argv[1],"rb"); if(!f){perror("rom");return 2;}
    if(fread(t.mem+0xF000,1,0x1000,f)!=0x1000){fprintf(stderr,"rom size\n");return 2;} fclose(f);
    f=fopen(argv[2],"rb"); if(f){ fseek(f,0,SEEK_END); long n=ftell(f); fseek(f,0,SEEK_SET); t.img.resize(n); fread(t.img.data(),1,n,f); fclose(f);} 
    t.nocard=(argc>4&&!strcmp(argv[4],"nocard"));
    if(getenv("LDR_LOG")) t.lg=fopen(getenv("LDR_LOG"),"w");
    memset(t.mem+0x2000,0x20,2000);
    t.SimRESET();
    long steps=0; const long MAX=400000000L;
    for(;steps<MAX;steps++){
        WORD pc=t.regs.r.w.PC;
        if(t.mem[pc]==0x20&&t.mem[(WORD)(pc+1)]==0xFE) break;   // BRA * : 終了/エラー停止
        t.SimONE();
    }
    std::string od=argv[3]; char p[512];
    for(int i=0;i<6;i++){ snprintf(p,sizeof p,"%s/win%d.bin",argv[3],i); f=fopen(p,"wb"); fwrite(t.win[i].data(),1,t.win[i].size(),f); fclose(f);} 
    snprintf(p,sizeof p,"%s/ext.txt",argv[3]); f=fopen(p,"w");
    for(int i=0;i<3;i++) for(int j=0;j<8;j++) if(t.ex[i][j].v) fprintf(f,"%d %d %u %u\n",i,j,t.ex[i][j].lba,t.ex[i][j].ns);
    fclose(f);
    snprintf(p,sizeof p,"%s/regs.txt",argv[3]); f=fopen(p,"w");
    fprintf(f,"status %02X\ndone %02X\ntypes %02X %02X %02X\ncfg",t.status,t.done,t.ftype[0],t.ftype[1],t.ftype[2]);
    for(int i=0;i<9;i++) fprintf(f," %02X",t.cfg[i]); fprintf(f,"\nsteps %ld\nblocks %d\n",steps,t.nblk); fclose(f);
    snprintf(p,sizeof p,"%s/screen.txt",argv[3]); f=fopen(p,"w");
    for(int r=0;r<25;r++){ char l[81]; memcpy(l,t.mem+0x2000+80*r,80); l[80]=0; int e=79; while(e>=0&&l[e]==' ')l[e--]=0; if(l[0]) fprintf(f,"%s\n",l); }
    fclose(f);
    if(t.lg) fclose(t.lg);
    return steps>=MAX?3:0;
}
