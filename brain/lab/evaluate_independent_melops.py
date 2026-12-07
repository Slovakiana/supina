"""Independent research cohort evaluation using frozen geometry rules.
No training or threshold selection on the new cohort.
"""
import json,collections
from pathlib import Path
import numpy as np
from PIL import Image
from supina_brain.features import prepare,extract
from supina_brain.multiregion import encode_regions
from supina_brain.verify import inliers
def main():
    root=Path("independent-crops")
    rows=json.loads((root/"manifest.json").read_text())
    original=json.loads(Path("brain/lab/results/melops-selection.json").read_text())
    ids=sorted({r["identity"] for r in rows})
    if set(ids)&{r["identity"] for r in original["records"]}:raise ValueError("Cohort overlap")
    known=set(ids[:len(ids)*2//3])
    groups=collections.defaultdict(list)
    for r in rows:groups[r["identity"],r["side"]].append(r)
    groups={k:sorted(v,key=lambda r:r["date"]) for k,v in groups.items() if len({r["date"] for r in v})>=2}
    cache={}
    def enc(row):
        p=root/row["file"]
        if str(p) not in cache:
            import hashlib
            if hashlib.sha256(p.read_bytes()).hexdigest()!=row["crop_sha256"]:raise ValueError("Crop hash mismatch")
            with Image.open(p) as im:a=np.asarray(im.convert("L"))
            cache[str(p)]=(extract(prepare(a,frame=False)[0]),encode_regions(a))
        return cache[str(p)]
    scores=[]
    for side in ("left","right"):
        refs={k[0]:enc(v[0]) for k,v in groups.items() if k[1]==side and k[0] in known}
        if len(refs)<2:continue
        for (fid,s),v in groups.items():
            if s!=side:continue
            for q in v[1:]:
                a,ar=enc(q);rank=[]
                for g,(b,br) in refs.items():
                    f=inliers(a,b);l=max((inliers(ar[n],br[n]) for n in ar.keys()&br.keys()),default=0)
                    rank.append((g,float(np.log1p(f)),float(np.log1p(f)+.5*np.log1p(l))))
                scores.append((fid,fid in known,rank))
    def eval_method(i,t,m):
        n=sum(k for _,k,_ in scores);u=len(scores)-n
        if not n or not u:raise ValueError("Insufficient independent queries")
        correct=accepted=false=0;unknown_ids={}
        for fid,k,cs in scores:
            rank=sorted(cs,key=lambda x:(-x[i],x[0]))
            ok=rank[0][i]>=t and rank[0][i]-rank[1][i]>=m
            correct+=k and rank[0][0]==fid;accepted+=k and ok and rank[0][0]==fid;false+=not k and ok
            if not k:unknown_ids[fid]=unknown_ids.get(fid,False) or ok
        return dict(top1=correct/n,known_accept=accepted/n,unknown_accept=false/u,known_queries=n,unknown_queries=u,unknown_identity_trials=len(unknown_ids),unknown_identity_errors=sum(unknown_ids.values()))
    report={"identities":len(ids),"photos":len(rows),"full":eval_method(1,2.,.5),"combined":eval_method(2,3.,.5),"note":"Frozen thresholds from earlier exploratory Melops cohort; no field carp validation or automatic promotion."}
    Path("independent-evaluation.json").write_text(json.dumps(report,indent=2));print(report)
if __name__=="__main__":main()
