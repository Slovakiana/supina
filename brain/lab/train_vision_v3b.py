"""Auxiliary species metric learning; never overwrite carp models."""
import json,os,collections,random
from pathlib import Path
import numpy as np
from PIL import Image,ImageOps
import torch
from torch.nn import functional as F
from train_vision_v2 import Encoder
from copy import deepcopy
from safetensors.torch import save_file
def main():
    torch.manual_seed(42);torch.set_num_threads(2);rng=random.Random(42)
    root=Path("melops-crops")
    rows=json.loads((root/"manifest.json").read_text())
    groups=collections.defaultdict(list);owners=collections.defaultdict(set)
    for r in rows:
        groups[r["split"],r["side"],r["identity"]].append(r)
        owners[r["identity"]].add(r["split"])
    if any(len(s)!=1 for s in owners.values()):raise ValueError("Identity leakage")
    groups={k:sorted(v,key=lambda r:r["date"]) for k,v in groups.items() if len({r["date"] for r in v})>=2}
    for split in ("train","validation","test"):
        if len({k[2] for k in groups if k[0]==split})<5:raise ValueError("Insufficient independent identities: "+split)
    model=Encoder();features={}
    for v in groups.values():
        for r in v:
            if r["file"] in features:continue
            with Image.open(root/r["file"]) as im:
                a=np.asarray(ImageOps.pad(im.convert("L"),(160,128),color=128),dtype=np.float32)/255
            features[r["file"]]=model.encode(torch.tensor(a)[None,None])[0]
    def f(r):return features[r["file"]]
    opt=torch.optim.AdamW(model.head.parameters(),lr=.001)
    keys=[k for k in groups if k[0]=="train" and any(j[0]==k[0] and j[1]==k[1] and j[2]!=k[2] for j in groups)]
    losses=[];best_state=None;best_validation=-1.;best_epoch=0
    def validation_top1():
        results=[]
        model.eval()
        with torch.no_grad():
            for side in ("left","right"):
                ks=sorted(k for k in groups if k[:2]==("validation",side))
                if len(ks)<2:continue
                gallery=model(torch.stack([f(groups[k][0]) for k in ks]))
                for i,k in enumerate(ks):
                    for row in groups[k][1:]:
                        results.append(int((model(f(row)[None])@gallery.T).argmax())==i)
        return float(np.mean(results)) if results else 0.
    for epoch in range(20):
        model.head.train()
        total=0
        for step in range(20):
            a=[];p=[];n=[]
            for _ in range(16):
                k=rng.choice(keys);x,y=rng.sample(groups[k],2)
                other=rng.choice([j for j in keys if j[1]==k[1] and j[2]!=k[2]])
                a.append(f(x));p.append(f(y));n.append(f(rng.choice(groups[other])))
            opt.zero_grad()
            loss=F.triplet_margin_loss(*(model(F.dropout(torch.stack(v),p=.20,training=True)) for v in (a,p,n)),margin=.3)
            loss.backward();opt.step();total+=loss.item()
        losses.append(total/20)
        v=validation_top1()
        if v>best_validation:
            best_validation=v;best_epoch=epoch+1;best_state=deepcopy(model.head.state_dict())
    model.head.load_state_dict(best_state)
    model.eval()
    def evaluate(split):
        results=[]
        with torch.no_grad():
            for side in ("left","right"):
                ks=sorted(k for k in groups if k[:2]==(split,side))
                if len(ks)<2:continue
                gallery=model(torch.stack([f(groups[k][0]) for k in ks]))
                for i,k in enumerate(ks):
                    for row in groups[k][1:]:
                        scores=(model(f(row)[None])@gallery.T)[0].numpy()
                        best=int(scores.argmax())
                        results.append((best==i,float(scores[best]),float(np.max(np.delete(scores,i)))))
        if not results:raise ValueError("Empty evaluation")
        return np.asarray(results)
    val=evaluate("validation");test=evaluate("test")
    def rates(rows,t):return float(np.mean((rows[:,0]==1)&(rows[:,1]>=t))),float(np.mean(rows[:,2]>=t))
    threshold=max(np.linspace(-1,1,201),key=lambda t:(rates(val,t)[0]-rates(val,t)[1],t))
    tar,far=rates(test,threshold)
    out=Path("brain/lab/results")
    save_file(model.head.state_dict(),str(out/"vision-v3b-aux-weights.safetensors"))
    report={"model":"supina-vision-v0.3-auxiliary","species":"Symphodus melops","status":"research_candidate","best_epoch":best_epoch,"validation_top1":best_validation,"source":"https://doi.org/10.5281/zenodo.17404087","license":"CC BY 4.0","split_counts":{s:len({k[2] for k in groups if k[0]==s}) for s in ("train","validation","test")},"test_queries":len(test),"test_top1":float(test[:,0].mean()),"threshold":float(threshold),"test_known_accept":tar,"test_simulated_unknown_accept":far,"loss_curve":losses,"note":"Auxiliary species only; padded aspect ratio and dropout, validation checkpoint selection; reused exploratory test split, not independent final validation."}
    (out/"vision-v3b-aux.json").write_text(json.dumps(report));print(report)
if __name__=="__main__":main()
