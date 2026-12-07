"""Compare full crop and regional geometry on the same identity-disjoint protocol."""
import json,collections,time
from pathlib import Path
import numpy as np
from PIL import Image
from supina_brain.features import prepare,extract
from supina_brain.multiregion import encode_regions
from supina_brain.verify import inliers
from supina_brain.landmark_graph import graph_evidence
def main():
    root=Path("melops-crops")
    groups=collections.defaultdict(list); splits=collections.defaultdict(set)
    for r in json.loads((root/"manifest.json").read_text()):
        groups[r["split"],r["side"],r["identity"]].append(r);splits[r["identity"]].add(r["split"])
    if any(len(v)!=1 for v in splits.values()):raise ValueError("Identity leakage")
    groups={k:sorted(v,key=lambda r:r["date"]) for k,v in groups.items() if len({r["date"] for r in v})>=2}
    enc={}
    def encode(row):
        p=row["file"]
        if p not in enc:
            with Image.open(root/p) as im: a=np.asarray(im.convert("L"))
            enc[p]=(extract(prepare(a,frame=False)[0]),encode_regions(a))
        return enc[p]
    def collect(split):
        # Split identities globally, not separately for each side.
        ids=sorted({k[2] for k in groups if k[0]==split})
        known=set(ids[:len(ids)*2//3]);rows=[]
        for side in ("left","right"):
            ks=sorted(k for k in groups if k[:2]==(split,side))
            refs=[(k[2],encode(groups[k][0])) for k in ks if k[2] in known]
            if len(refs)<2:continue
            for k in ks:
                for q in groups[k][1:]:
                    a,ar=encode(q);scores=[]
                    for fid,(b,br) in refs:
                        full=inliers(a,b)
                        local=max((inliers(ar[n],br[n]) for n in ar.keys()&br.keys()),default=0)
                        scores.append((fid,full,local,graph_evidence(a,b)['score']))
                    rows.append((k[2],k[2] in known,scores))
        return rows
    val=collect("validation");test=collect("test")
    def evaluate(rows,alpha,beta,threshold,margin):
        known=[r for r in rows if r[1]];unknown=[r for r in rows if not r[1]]
        if not known or not unknown:raise ValueError("Empty split")
        correct=accepted=false=0;matches=[]
        for fid,is_known,cs in rows:
            rank=sorted([(g,float(np.log1p(f)+alpha*np.log1p(l)+beta*np.log1p(h))) for g,f,l,h in cs],key=lambda x:(-x[1],x[0]))
            best=rank[0];ok=best[1]>=threshold and best[1]-rank[1][1]>=margin
            correct+=is_known and best[0]==fid;accepted+=is_known and ok and best[0]==fid;false+=not is_known and ok
        return dict(top1=correct/len(known),known_accept=accepted/len(known),unknown_accept=false/len(unknown),known_queries=len(known),unknown_queries=len(unknown))
    def select(betas):
        opts=[]
        for a in (.5,):
          for b in betas:
            for t in (1.5,2.,2.5,3.,3.5,4.,5.):
                for m in (0.,.25,.5,1.):
                    v=evaluate(val,a,b,t,m);opts.append((v['known_accept']-v['unknown_accept'],-v['unknown_accept'],-b,t,m,a,b))
        _,_,_,t,m,a,b=max(opts)
        return dict(alpha=a,beta=b,threshold=t,margin=m,**evaluate(test,a,b,t,m))
    report=dict(baseline=select([0.]),graph_candidate=select([0.,.25,.5,1.,2.]),note="Exploratory reused Melops identities, whole-identity unknown exclusion; no carp field calibration.")
    Path("brain/lab/results/brain2-landmark-graph.json").write_text(json.dumps(report,indent=2));print(report)
if __name__=="__main__":main()
