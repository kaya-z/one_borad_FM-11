#!/usr/bin/env python3
# dis09_v0.1.py  版: 0.1  作成: 2026-12-10  ライセンス: MIT
# 6809 の簡易逆アセンブラ（ページ 0/2/3 の主な命令）。使い方: dis09_v0.1.py <bin> <ベース16進> <開始16進> <終了16進>
import sys
# 6809 逆アセンブラ（簡易）。モード: i=inherent, b=imm8, w=imm16, d=direct, x=indexed, e=extended, r=rel8, R=rel16, t=tfr/exg, p=pshs/puls
P0={}
def A(op,n,m): P0[op]=(n,m)
for op,n,m in [(0x00,'NEG','d'),(0x03,'COM','d'),(0x04,'LSR','d'),(0x06,'ROR','d'),(0x07,'ASR','d'),(0x08,'ASL','d'),(0x09,'ROL','d'),(0x0A,'DEC','d'),(0x0C,'INC','d'),(0x0D,'TST','d'),(0x0E,'JMP','d'),(0x0F,'CLR','d'),
 (0x12,'NOP','i'),(0x13,'SYNC','i'),(0x16,'LBRA','R'),(0x17,'LBSR','R'),(0x19,'DAA','i'),(0x1A,'ORCC','b'),(0x1C,'ANDCC','b'),(0x1D,'SEX','i'),(0x1E,'EXG','t'),(0x1F,'TFR','t'),
 (0x30,'LEAX','x'),(0x31,'LEAY','x'),(0x32,'LEAS','x'),(0x33,'LEAU','x'),(0x34,'PSHS','p'),(0x35,'PULS','p'),(0x36,'PSHU','p'),(0x37,'PULU','p'),(0x39,'RTS','i'),(0x3A,'ABX','i'),(0x3B,'RTI','i'),(0x3C,'CWAI','b'),(0x3D,'MUL','i'),(0x3F,'SWI','i')]: A(op,n,m)
for i,n in enumerate(['BRA','BRN','BHI','BLS','BCC','BCS','BNE','BEQ','BVC','BVS','BPL','BMI','BGE','BLT','BGT','BLE']): A(0x20+i,n,'r')
for base,suf in [(0x40,'A'),(0x50,'B')]:
    for o,n in [(0,'NEG'),(3,'COM'),(4,'LSR'),(6,'ROR'),(7,'ASR'),(8,'ASL'),(9,'ROL'),(0xA,'DEC'),(0xC,'INC'),(0xD,'TST'),(0xF,'CLR')]: A(base+o,n+suf,'i')
for base,m in [(0x60,'x'),(0x70,'e')]:
    for o,n in [(0,'NEG'),(3,'COM'),(4,'LSR'),(6,'ROR'),(7,'ASR'),(8,'ASL'),(9,'ROL'),(0xA,'DEC'),(0xC,'INC'),(0xD,'TST'),(0xE,'JMP'),(0xF,'CLR')]: A(base+o,n,m)
ALU=['SUB','CMP','SBC','?','AND','BIT','LD','ST','EOR','ADC','OR','ADD']
for hi,reg,mm in [(0x80,'A','b'),(0x90,'A','d'),(0xA0,'A','x'),(0xB0,'A','e'),(0xC0,'B','b'),(0xD0,'B','d'),(0xE0,'B','x'),(0xF0,'B','e')]:
    for o,n in enumerate(ALU):
        if n=='?': continue
        if n=='ST' and mm=='b': continue
        A(hi+o,n+reg,mm)
    imm16 = 'w' if mm=='b' else mm
    if reg=='A':
        A(hi+3,'SUBD',imm16); A(hi+0xC,'CMPX',imm16); A(hi+0xE,'LDX',imm16)
        if mm!='b': A(hi+0xF,'STX',mm); A(hi+0xD,'JSR',mm)
        else: A(0x8D,'BSR','r')
    else:
        A(hi+3,'ADDD',imm16); A(hi+0xC,'LDD',imm16); A(hi+0xE,'LDU',imm16)
        if mm!='b': A(hi+0xD,'STD',mm); A(hi+0xF,'STU',mm)
P10={0x3F:('SWI2','i')}; P11={0x3F:('SWI3','i')}
for i,n in enumerate(['LBRA','LBRN','LBHI','LBLS','LBCC','LBCS','LBNE','LBEQ','LBVC','LBVS','LBPL','LBMI','LBGE','LBLT','LBGT','LBLE']):
    if i: P10[0x20+i]=(n,'R')
for hi,mm in [(0x80,'w'),(0x90,'d'),(0xA0,'x'),(0xB0,'e')]:
    P10[hi+3]=('CMPD',mm); P10[hi+0xC]=('CMPY',mm); P10[hi+0xE]=('LDY',mm)
    if mm!='w': P10[hi+0xF]=('STY',mm)
    P11[hi+3]=('CMPU',mm); P11[hi+0xC]=('CMPS',mm)
for hi,mm in [(0xC0,'w'),(0xD0,'d'),(0xE0,'x'),(0xF0,'e')]:
    P10[hi+0xE]=('LDS',mm)
    if mm!='w': P10[hi+0xF]=('STS',mm)
RR=['D','X','Y','U','S','PC','?','?','A','B','CC','DP','?','?','?','?']
def idx(m,pc):
    pb=m[pc]; pc+=1; r='XYUS'[(pb>>5)&3]
    if not pb&0x80:
        o=pb&0x1F; o=o-32 if o&0x10 else o; return f'{o},{r}',pc
    ind=pb&0x10; t=pb&0x0F; s=''
    if t==0: s=f',{r}+'
    elif t==1: s=f',{r}++'
    elif t==2: s=f',-{r}'
    elif t==3: s=f',--{r}'
    elif t==4: s=f',{r}'
    elif t==5: s=f'B,{r}'
    elif t==6: s=f'A,{r}'
    elif t==8: o=m[pc]; pc+=1; o=o-256 if o>127 else o; s=f'{o},{r}'
    elif t==9: o=m[pc]<<8|m[pc+1]; pc+=2; s=f'${o:04X},{r}'
    elif t==0xB: s=f'D,{r}'
    elif t==0xC: o=m[pc]; pc+=1; o=o-256 if o>127 else o; s=f'{o},PCR'
    elif t==0xD: o=m[pc]<<8|m[pc+1]; pc+=2; s=f'${o:04X},PCR'
    elif t==0xF: o=m[pc]<<8|m[pc+1]; pc+=2; s=f'${o:04X}'
    else: s='??'
    return (f'[{s}]' if ind else s),pc
def dis(m,base,start,end):
    pc=start-base
    while pc+base<end:
        a=pc+base; op=m[pc]; pc+=1; tab=P0
        if op in (0x10,0x11): tab=P10 if op==0x10 else P11; op=m[pc]; pc+=1
        n,md=tab.get(op,('FCB $%02X'%op,'i'))
        if md=='i': s=''
        elif md=='b': s=f'#${m[pc]:02X}'; pc+=1
        elif md=='w': s=f'#${m[pc]<<8|m[pc+1]:04X}'; pc+=2
        elif md=='d': s=f'<${m[pc]:02X}'; pc+=1
        elif md=='e': s=f'${m[pc]<<8|m[pc+1]:04X}'; pc+=2
        elif md=='x': s,pc=idx(m,pc)
        elif md=='r': o=m[pc]; pc+=1; o=o-256 if o>127 else o; s=f'${(pc+base+o)&0xFFFF:04X}'
        elif md=='R': o=m[pc]<<8|m[pc+1]; pc+=2; o=o-65536 if o>32767 else o; s=f'${(pc+base+o)&0xFFFF:04X}'
        elif md=='t': b=m[pc]; pc+=1; s=f'{RR[b>>4]},{RR[b&15]}'
        elif md=='p': b=m[pc]; pc+=1; names=['CC','A','B','DP','X','Y','U' if n.endswith('S') else 'S','PC']; s=','.join(names[i] for i in range(8) if b>>i&1)
        print(f'{a:04X}  {m[a-base:pc].hex():10} {n} {s}')
m=open(sys.argv[1],'rb').read(); base=int(sys.argv[2],16)
dis(m,base,int(sys.argv[3],16),int(sys.argv[4],16))
