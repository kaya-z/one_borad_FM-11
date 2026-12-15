#!/usr/bin/env python3
# zt_racez80_v0.1.py  版: 0.1  作成: 2026-12-14  racez80 の総 T 数・メモリアクセス数を数える（命令の部分集合のみ）
import sys, importlib.util
import os
R=os.path.join(os.path.dirname(os.path.abspath(__file__)),'..')+'/'
sp=importlib.util.spec_from_file_location('a',R+'tools/z80asm_v0.1.py');a=importlib.util.module_from_spec(sp);sp.loader.exec_module(a)
base,data=a.assemble(open(R+'os9/racez80_v0.3.asm',encoding='utf-8').read())
M=bytearray(65536);M[0:len(data)]=data
r=dict(A=0,B=0,C=0,D=0,E=0,H=0,L=0);F_C=F_Z=F_S=0;sp_=0;pc=0
T=0;ACC=0;M1=0;NI=0
def rd(x):
    global ACC;ACC+=1;return M[x&0xffff]
def wr(x,v):
    global ACC;ACC+=1;M[x&0xffff]=v&0xff
def fetch():
    global pc;v=rd(pc);pc=(pc+1)&0xffff;return v
def op1():
    global M1;M1+=1;return fetch()
def n16():
    lo=fetch();return lo|(fetch()<<8)
def hl(): return (r['H']<<8)|r['L']
def de(): return (r['D']<<8)|r['E']
def sethl(v): r['H']=(v>>8)&0xff;r['L']=v&0xff
def setde(v): r['D']=(v>>8)&0xff;r['E']=v&0xff
REG=['B','C','D','E','H','L',None,'A']
def push(v):
    global sp_;sp_=(sp_-1)&0xffff;wr(sp_,v>>8);sp_=(sp_-1)&0xffff;wr(sp_,v)
def pop():
    global sp_;lo=rd(sp_);sp_=(sp_+1)&0xffff;hi=rd(sp_);sp_=(sp_+1)&0xffff;return lo|(hi<<8)
def flags8(v):
    global F_Z,F_S;F_Z=int((v&0xff)==0);F_S=(v>>7)&1
rows=0
while True:
    NI+=1;o=op1()
    if o==0x76: T+=4;break
    elif o in(0x01,0x11,0x21,0x31):
        v=n16();T+=10
        if o==0x11:setde(v)
        elif o==0x21:sethl(v)
        elif o==0x31:sp_=v
        else:r['B']=v>>8;r['C']=v&0xff
    elif (o&0xc7)==0x06: r[REG[(o>>3)&7]]=fetch();T+=7
    elif 0x40<=o<=0x7f and (o&7)!=6 and ((o>>3)&7)!=6: r[REG[(o>>3)&7]]=r[REG[o&7]];T+=4
    elif o==0x77: wr(hl(),r['A']);T+=7
    elif o==0x32: wr(n16(),r['A']);T+=13
    elif o==0x3a: r['A']=rd(n16());T+=13
    elif o==0x22: x=n16();wr(x,r['L']);wr(x+1,r['H']);T+=16
    elif o==0x2a: x=n16();r['L']=rd(x);r['H']=rd(x+1);T+=16
    elif o==0xaf: r['A']=0;F_C=0;flags8(0);T+=4
    elif o==0xb7: F_C=0;flags8(r['A']);T+=4
    elif o==0xd3: fetch();T+=11
    elif o in(0x09,0x19,0x29):
        s={0x09:(r['B']<<8)|r['C'],0x19:de(),0x29:hl()}[o];v=hl()+s;F_C=v>>16;sethl(v&0xffff);T+=11
    elif o==0x2f: r['A']^=0xff;T+=4
    elif o==0x23: sethl((hl()+1)&0xffff);T+=6
    elif o==0x13: setde((de()+1)&0xffff);T+=6
    elif o==0x3c: r['A']=(r['A']+1)&0xff;flags8(r['A']);T+=4
    elif o==0x3d: r['A']=(r['A']-1)&0xff;flags8(r['A']);T+=4
    elif o==0xfe: n=fetch();v=r['A']-n;F_C=int(v<0);flags8(v);T+=7
    elif o==0xe6: r['A']&=fetch();F_C=0;flags8(r['A']);T+=7
    elif o==0xee: r['A']^=fetch();F_C=0;flags8(r['A']);T+=7
    elif o==0xaa: r['A']^=r['D'];F_C=0;flags8(r['A']);T+=4
    elif o==0x07: c=r['A']>>7;r['A']=((r['A']<<1)|c)&0xff;F_C=c;T+=4
    elif o==0xcd: x=n16();push(pc);pc=x;T+=17
    elif o==0xc9: pc=pop();T+=10
    elif o==0xc8:
        if F_Z: pc=pop();T+=11
        else: T+=5
    elif o==0xe5: push(hl());T+=11
    elif o==0xe1: sethl(pop());T+=10
    elif o==0x18: d=fetch();pc=(pc+(d-256 if d>127 else d))&0xffff;T+=12
    elif o in(0x20,0x28,0x30,0x38):
        d=fetch();cond={0x20:not F_Z,0x28:F_Z,0x30:not F_C,0x38:F_C}[o]
        if cond: pc=(pc+(d-256 if d>127 else d))&0xffff;T+=12
        else: T+=7
    elif o==0x10:
        d=fetch();r['B']=(r['B']-1)&0xff
        if r['B']: pc=(pc+(d-256 if d>127 else d))&0xffff;T+=13
        else: T+=8
    elif o==0xc2:
        x=n16();T+=10
        if not F_Z: pc=x
    elif o==0xc3: pc=n16();T+=10
    elif o==0xed:
        o2=op1()
        if o2==0x5b: x=n16();r['E']=rd(x);r['D']=rd(x+1);T+=20
        elif o2==0x52: v=hl()-de()-F_C;F_C=int(v<0);v&=0xffff;sethl(v);F_Z=int(v==0);F_S=v>>15;T+=15
        else: sys.exit('ED %02x at %04x'%(o2,pc))
    elif o==0xcb:
        o2=op1()
        if o2==0x3f: F_C=r['A']&1;r['A']>>=1;flags8(r['A']);T+=8
        elif (o2&0xc0)==0x40 and (o2&7)!=6: b=(o2>>3)&7;F_Z=int(not (r[REG[o2&7]]>>b)&1);T+=8
        else: sys.exit('CB %02x at %04x'%(o2,pc))
    else: sys.exit('op %02x at %04x'%(o,pc-1))
print('instr=%d T=%d acc=%d m1=%d acc/T=%.4f'%(NI,T,ACC,M1,ACC/T))
for eff in (7.714286,):
    print('nostall %.3f s'%(T/eff/1e6))
