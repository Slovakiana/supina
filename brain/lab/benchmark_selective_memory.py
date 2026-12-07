"""Select historical references using only past data; calibrate on validation identities."""
import json,collections
from pathlib import Path
import numpy as np
from PIL import Image
from supina_brain.features import prepare,extract
from supina_brain.verify import inliers
from supina_brain.quality import assess
def main():
    root=Path("melops-crops")
    groups=collections.defaultdict(list)
    for r in json.loads((root/"manifest.json").read_text()):
        if r["split"] in ("validation","test"):groups[r["split"],r["identity"],r["side"]].append(r)
    groups={k:sorted(v,key=lambda r:r["date"]) for k,v in groups.items()}
    if {k[1] for k in groups if k[0]=="validation"} & {k[1] for k in groups if k[0]=="test"}:raise ValueError("Identity leakage")
    cache={}
    def enc(r):
        p=r["file"]
        if p not in cache:
            with Image.open(root/p) as im:a=np.asarray(im.convert("L"))
            f=extract(prepare(a,frame=False)[0]);q=assess(a)
            cache[p]=(f,float(np.log1p(q["focus_indicator"]))*np.log1p(len(f))*(1-q["dark_fraction"])*(1-q["bright_fraction"]))
        return cache[p]
    def collect(split):
        ids=sorted({k[1] for k in groups if k[0]==split});known=set(ids[:len(ids)*2//3]);out=[]
        for (sp,fid,side),seq in groups.items():
            if sp!=split:continue
            for q in seq[1:]:
                refs={g:[r for r in s if r["date"]<q["date"]] for (p,g,b),s in groups.items() if p==split and b==side and g in known}
                refs={g:s for g,s in refs.items() if s}
                if len(refs)<2 or (fid in known and fid not in refs):continue
                f,_=enc(q); scores={}
                for g,s in refs.items():
                    scores[g]=[(inliers(f,enc(r)[0]),enc(r)[1],r["date"]) for r in s]
                out.append((fid,fid in known,scores))
        return out
    def evaluate(rows,mode,t,m):
        n=sum(k for _,k,_ in rows);u=len(rows)-n
        if not n or not u:raise ValueError("Empty split")
        correct=accepted=false=0
        for fid,known,scores in rows:
            def score(v):
                if mode=="first":return v[0][0]
                if mode=="recent":return v[-1][0]
                if mode=="quality":return max(v,key=lambda x:(x[1],x[2]))[0]
                if mode=="max":return max(x[0] for x in v)
                chosen=sorted(v,key=lambda x:(x[1],x[2]),reverse=True)[:2]
                z=sorted([x[0] for x in chosen],reverse=True)
                return z[0] if len(z)==1 else .75*z[0]+.25*z[1]
            rank=sorted([(g,score(v)) for g,v in scores.items()],key=lambda x:(-x[1],x[0]))
            g,s=rank[0];ok=s>=t and s-rank[1][1]>=m
            correct+=known and g==fid;accepted+=known and g==fid and ok;false+=not known and ok
        return dict(top1=correct/n,known_accept=accepted/n,unknown_accept=false/u,known_queries=n,unknown_queries=u)
    val,test=collect("validation"),collect("test")
    def select(modes):
        opts=[]
        for mode in modes:
            for t in (8,12,16,20,25,30,40):
                for m in (1,3,5,8):
                    v=evaluate(val,mode,t,m)
                    opts.append((v["known_accept"]-v["unknown_accept"],-v["unknown_accept"],v["known_accept"],mode,t,m))
        _,_,_,mode,t,m=max(opts)
        return dict(mode=mode,threshold=t,margin=m,**evaluate(test,mode,t,m))
    report={"baseline":select(["first"]),"candidate":select(["first","recent","quality","max","quality_consensus"]),"note":"Reused exploratory Melops split; past-only references; no promotion."}
    Path("brain/lab/results/brain2-selective-memory.json").write_text(json.dumps(report,indent=2));print(report)
if __name__=="__main__":main()
