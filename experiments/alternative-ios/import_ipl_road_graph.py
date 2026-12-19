#!/usr/bin/env python3
"""Import verified detached VC-style car paths only, with independent target-map survey controls."""
import argparse
from collections import defaultdict
import hashlib
import json
import math
from pathlib import Path
import import_road_graph as common
from import_road_graph import require


def groups(data):
    active = False
    header = None
    rows = []
    sections = 0
    for line in data.decode("latin1").splitlines():
        require(len(line) <= 2048, "oversized IPL line")
        line = line.split('#',1)[0].strip()
        if not line:
            continue
        if not active:
            if line.lower() == "path":
                active = True
                sections += 1
            continue
        if line.lower() == "end":
            require(header is None, "partial 12-row IPL group")
            active = False
            continue
        fields = [s.strip() for s in line.split(",")]
        if header is None:
            require(len(fields)==2, "unknown IPL group header")
            header, model = map(int, fields)
            require(header in (0,1,2) and model == -1, "only detached IPL paths are supported")
            rows = []
        else:
            rows.append(fields)
            if len(rows)==12:
                if header == 1:
                    yield rows
                header = None
    require(sections and not active, "missing or unterminated IPL path section")


def parse_car(fields):
    require(len(fields) in (12,13), "unsupported IPL car row")
    values = [float(x) for x in fields]
    require(all(math.isfinite(v) for v in values), "nonfinite IPL row")
    typ,nxt,_,x,y,z,_,left,right,tier,flags,_ = values[:12]
    require(all(v.is_integer() for v in (typ,nxt,left,right,tier,flags)) and typ in (0,1,2)
            and -1<=nxt<=11 and 0<=flags<=255 and 0<=left<=7 and 0<=right<=7 and 0<=tier<=3,
            "invalid IPL node semantics")
    xyz = (x/16,y/16,z/16)
    require(all(abs(v)<=100000 for v in xyz), "IPL world coordinate out of bounds")
    # Nonzero unknown extension/legacy cross flag is not interpreted as drive permission.
    return (int(typ),int(nxt),xyz,int(tier),left>0 and right>0 and flags==0
            and values[2]==0 and (len(values)==12 or values[12]==0))


def build(sources, binding, map_id):
    speeds = common.verified_profile(binding,map_id)
    hashes = {name:hashlib.sha256(data).hexdigest() for name,data in sources.items()}
    require(binding.get('iplSHA256')==hashes, "IPL basename/hash set != surveyed source receipt")
    nodes={}; adjacency=[]; extern=defaultdict(list); count=skipped=0
    for name in sorted(sources):
        for rows in groups(sources[name]):
            count+=1
            require(count<=14000,"too many car groups")
            base=count*12
            parsed=[parse_car(f) for f in rows]
            usable=all(ok for kind,_,_,_,ok in parsed if kind)
            for i,(kind,nxt,point,tier,ok) in enumerate(parsed):
                if kind and nxt!=-1:
                    require(parsed[nxt][0] and nxt!=i, "bad within-group link")
                if kind==1:
                    # Include disabled/one-way endpoints for ambiguity checks; never route through one.
                    extern[point].append(base+i)
                if usable and kind:
                    nodes[base+i]=(point,tier)
                    if nxt!=-1:
                        adjacency.append((base+i,base+nxt))
            if not usable:
                skipped+=1
    # Never infer roads by closeness or join bridges by XY alone. Only isolated EXACT XYZ external pairs.
    alias={}
    for ids in extern.values():
        if len(ids)==2 and ids[0]//12!=ids[1]//12 and all(i in nodes for i in ids):
            alias[ids[1]]=ids[0]
    edges={}; used=set()
    for i,j in adjacency:
        p,tier1=nodes[i]; q,tier2=nodes[j]
        a,b=alias.get(i,i),alias.get(j,j)
        if a==b or p[:2]==q[:2]: continue
        for u,v,t in ((a,b,tier1),(b,a,tier2)):
            seconds=math.dist(p,q)*3.6/speeds[t]
            require(1e-6<=seconds<=86400,"invalid nominal travel time")
            edges[u,v]=min(seconds,edges.get((u,v),math.inf))
            used.update((u,v))
    require(2<=len(used)<=75000 and 1<=len(edges)<=180000,"no traversable two-way road network or too large")
    common.survey([nodes[i][0] for i in used],binding.get('surveyedRoadNodes'))
    graph={'version':1,'mapID':map_id,
           'nodes':[{'id':i,'x':nodes[i][0][0],'y':nodes[i][0][1]} for i in sorted(used)],
           'edges':[{'from':a,'to':b,'seconds':s} for (a,b),s in edges.items()]}
    return graph, {'carGroups':count,'omittedGroups':skipped,'externalMatches':len(alias)}


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--ipl',nargs='+',required=True,type=Path)
    parser.add_argument('--binding',required=True,type=Path)
    parser.add_argument('--map-id',required=True)
    parser.add_argument('--out',required=True,type=Path)
    args=parser.parse_args()
    try:
        common.check_output(args.out,[*args.ipl,args.binding])
        require(1<=len(args.ipl)<=8 and len({p.name for p in args.ipl})==len(args.ipl),"1..8 unique IPL basenames required")
        budget=24*1024*1024; sources={}
        for p in args.ipl:
            data=common.bounded_file(p,min(budget,8*1024*1024))
            sources[p.name]=data; budget-=len(data)
        receipt=json.loads(common.bounded_file(args.binding,16384),object_pairs_hook=common.unique_keys)
        graph,stats=build(sources,receipt,args.map_id)
        print(json.dumps({**common.write_graph(graph,args.out),**stats}))
    except (ValueError,OSError,RecursionError) as exc:
        parser.exit(1,f"IPL import failed: {exc}\n")

if __name__=='__main__': main()
