"""Compare geometry, pretrained embeddings and learned metric on identical Melops queries."""
import sys,json,collections,os
from pathlib import Path
import cv2,numpy as np,torch
from PIL import Image,ImageOps
from torch.nn import functional as F
from safetensors.torch import load_file
from train_vision_v2 import Encoder
from supina_brain.features import prepare,extract
from supina_brain.verify import inliers
def main():
    torch.set_num_threads(2)
    root=Path("melops-crops")
    rows=json.loads((root/"manifest.json").read_text())
    groups=collections.defaultdict(list);splits=collections.defaultdict(set)
    for r in rows:
        groups[r["split"],r["side"],r["identity"]].append(r)
        splits[r["identity"]].add(r["split"])
    if any(len(s)!=1 for s in splits.values()):raise ValueError("Identity leakage")
    groups={k:sorted(v,key=lambda r:r["date"]) for k,v in groups.items() if len({r["date"] for r in v})>=2}
    model=Encoder();model.head.load_state_dict(load_file("brain/lab/results/vision-v3-aux-weights.safetensors"));model.eval()
    features={};emb={};learned={}
    for k,rs in groups.items():
        if k[0]=="train":continue
        for r in rs:
            p=r["file"]
            with Image.open(root/p) as im:
                gray=np.asarray(im.convert("L"))
                a=np.asarray(ImageOps.fit(im.convert("L"),(160,128)),dtype=np.float32)/255
            features[p]=extract(prepare(gray,frame=False)[0])
            with torch.no_grad():
                x=model.encode(torch.tensor(a)[None,None]);emb[p]=F.normalize(x,dim=1)[0].numpy();learned[p]=model(x)[0].numpy()
    def collect(split):
        out=[]
        for side in ("left","right"):
            ks=sorted(k for k in groups if k[:2]==(split,side))
            if len(ks)<2:continue
            refs=[groups[k][0]["file"] for k in ks]
            for i,k in enumerate(ks):
                for row in groups[k][1:]:
                    p=row["file"]
                    geom=np.array([inliers(features[p],features[g]) for g in refs])
                    raw=np.array([emb[p]@emb[g] for g in refs])
                    metric=np.array([learned[p]@learned[g] for g in refs])
                    out.append((i,geom,raw,metric))
        return out
    val=collect("validation");test=collect("test")
    if not val or not test:raise ValueError("Empty evaluation")
    def score(row,mode,alpha):
        _,g,r,m=row
        if mode=="geometry":return g
        if mode=="pretrained":return r
        if mode=="learned":return m
        return np.log1p(g)+alpha*r
    def rates(rows,mode,alpha,t):
        correct=accepted=unknown=0
        for row in rows:
            i=row[0];s=score(row,mode,alpha);b=int(np.argmax(s))
            correct+=b==i
            accepted+=b==i and s[b]>=t
            unknown+=np.max(np.delete(s,i))>=t
        return dict(top1=correct/len(rows),known_accept=accepted/len(rows),simulated_unknown_accept=unknown/len(rows))
    results={}
    for mode in ("geometry","pretrained","learned","hybrid"):
        alphas=(0.,.25,.5,1.,2.) if mode=="hybrid" else (0.,)
        candidates=[]
        for a in alphas:
            values=np.concatenate([score(row,mode,a) for row in val])
            for t in np.unique(np.r_[values,np.nextafter(values.max(),np.inf)]):
                v=rates(val,mode,a,t);candidates.append((v["known_accept"]-v["simulated_unknown_accept"],v["known_accept"],-a,float(t),a))
        _,_,_,t,a=max(candidates)
        results[mode]={"threshold":t,"alpha":a,**rates(test,mode,a,t)}
    report={"run_id":os.environ.get("GITHUB_RUN_ID"),"test_queries":len(test),"validation_queries":len(val),"methods":results,"note":"Same Melops split reused for exploratory diagnosis. Unknown simulated by excluding own identity; not carp validation."}
    Path("brain/lab/results/melops-diagnostics.json").write_text(json.dumps(report,indent=2));print(report)
if __name__=="__main__":main()
