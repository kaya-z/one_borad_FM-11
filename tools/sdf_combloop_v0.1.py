#!/usr/bin/env python3
# sdf_combloop_v0.1.py  版: 0.1  作成: 2026-12-10  ライセンス: MIT
# SDF（Gowin、-gen_sdf 1）の INTERCONNECT とセルの組み合わせ IOPATH からグラフを作り、ビット単位の組み合わせループを探す。使い方: sdf_combloop_v0.1.py <fm11.sdf>
txt=open(sys.argv[1],encoding='utf-8',errors='replace').read()
IC={}
for m in re.finditer(r'\(INTERCONNECT (\S+) (\S+) \(',txt): IC[m.group(2)]=m.group(1)
G=collections.defaultdict(list)   # 出力ピン -> 依存する出力ピン（組み合わせのみ）
SEQ_CLK={'CLK','CLKA','CLKB','PCLK','FCLK','HCLKIN'}
for m in re.finditer(r'\(CELLTYPE "(\w+)"\)\s*\(INSTANCE (\S+)\)(.*?)\n  \)',txt,re.S):
    ty,i=m.group(1),m.group(2)
    for p in re.finditer(r'\(IOPATH (\S+) (\S+) \(',m.group(3)):
        a,o=p.group(1),p.group(2)
        if a in SEQ_CLK or a in ('CLEAR','PRESET','RESET','SET'): continue
        src=IC.get(i+'/'+a)
        if src: G[i+'/'+o].append(src)
sys.setrecursionlimit(100000)
color={}; loops=[]
def dfs(u,path):
    color[u]=1; path.append(u)
    for v in G.get(u,[]):
        c=color.get(v,0)
        if c==1: loops.append(path[path.index(v):]+[v])
        elif c==0: dfs(v,path)
    path.pop(); color[u]=2
for u in list(G):
    if color.get(u,0)==0: dfs(u,[])
print('nodes',len(G),'loops',len(loops))
for l in loops[:10]: print(' -> '.join(x.replace('\\','') for x in l))
