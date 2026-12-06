"""Small image CNN metric-learning experiment on labeled public ROI crops.
No production photos. Identity-disjoint splits, session-01 gallery.
"""
import json, os, re, zipfile, sys
from pathlib import Path, PurePosixPath
import cv2
import numpy as np
import torch
from torch import nn
import torch.nn.functional as F
sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
from research import archives, download_disk

class Encoder(nn.Module):
    def __init__(self):
        super().__init__()
        self.net=nn.Sequential(nn.Conv2d(1,16,5,2,2),nn.BatchNorm2d(16),nn.ReLU(),
            nn.Conv2d(16,32,3,2,1),nn.BatchNorm2d(32),nn.ReLU(),
            nn.Conv2d(32,64,3,2,1),nn.BatchNorm2d(64),nn.ReLU(),
            nn.AdaptiveAvgPool2d((4,4)),nn.Flatten(),nn.Linear(1024,64))
    def forward(self,x):
        return F.normalize(self.net(x),dim=1)

def load():
    license,files=archives(7654255)
    if license.get("id")!="cc-by-4.0": raise RuntimeError("Unexpected license")
    name,size,url=next(f for f in files if f[0]=="Processed.zip")
    data={}
    with download_disk(url,size) as raw, zipfile.ZipFile(raw) as z:
        for item in sorted(z.infolist(),key=lambda i:i.filename):
            p=PurePosixPath(item.filename.replace(chr(92),"/")).parts
            if len(p)<4 or item.is_dir() or item.file_size>8*1024*1024: continue
            s,zone,fid,file=p[-4:]
            if s not in ("01","02","03","04") or zone not in ("ROI1","ROI2") or not file.lower().endswith((".jpg",".jpeg",".png",".bmp")): continue
            key=(zone,s,re.sub(r"^roi(fish)?","",fid,flags=re.I))
            if key in data: continue
            img=cv2.imdecode(np.frombuffer(z.read(item),np.uint8),cv2.IMREAD_GRAYSCALE)
            if img is None or img.size>16_000_000: continue
            data[key]=cv2.resize(img,(160,128),interpolation=cv2.INTER_AREA)
    return data

def main():
    torch.manual_seed(42); torch.set_num_threads(2)
    rng=np.random.default_rng(42)
    data=load()
    ids=sorted({k[2] for k in data if all((z,s,k[2]) in data for z in ("ROI1","ROI2") for s in ("01","02","03","04"))})
    if len(ids)<15: raise ValueError("Insufficient complete identities")
    ids=rng.permutation(ids); n=len(ids)
    splits={"train":set(ids[:int(n*.6)]),"validation":set(ids[int(n*.6):int(n*.8)]),"test":set(ids[int(n*.8):])}
    def tensor(keys):
        return torch.tensor(np.stack([data[k] for k in keys]),dtype=torch.float32).unsqueeze(1)/255.
    def augment(x):
        # Mild translations and brightness; independent per batch.
        x=torch.roll(x,(int(rng.integers(-4,5)),int(rng.integers(-4,5))),dims=(-2,-1))
        return (x*float(rng.uniform(.85,1.15))+float(rng.uniform(-.06,.06))).clamp(0,1)
    model=Encoder(); opt=torch.optim.AdamW(model.parameters(),lr=.001)
    trainids=sorted(splits["train"]); losses=[]
    for epoch in range(25):
        model.train(); total=0.
        for _ in range(20):
            a=[];p=[];neg=[]
            for _ in range(16):
                z=str(rng.choice(["ROI1","ROI2"])); f=str(rng.choice(trainids)); g=str(rng.choice([i for i in trainids if i!=f]))
                s,t=rng.choice(["01","02","03","04"],2,replace=False)
                a.append((z,s,f));p.append((z,t,f));neg.append((z,t,g))
            opt.zero_grad()
            loss=F.triplet_margin_loss(model(augment(tensor(a))),model(augment(tensor(p))),model(augment(tensor(neg))),margin=.3)
            loss.backward();opt.step();total+=loss.item()
        losses.append(total/20); print(epoch+1,losses[-1],flush=True)
    model.eval()
    def evaluate(subset):
        rows=[]; points=[]
        with torch.no_grad():
            for z in ("ROI1","ROI2"):
                gallery=sorted(subset)
                ref=model(tensor([(z,"01",f) for f in gallery])).numpy()
                for s in ("02","03","04"):
                    q=model(tensor([(z,s,f) for f in gallery])).numpy()
                    sims=q@ref.T
                    for i,f in enumerate(gallery):
                        best=int(sims[i].argmax()); foreign=float(np.max(np.delete(sims[i],i)))
                        rows.append(dict(roi=z,session=s,identity=f,predicted=gallery[best],score=float(sims[i,best]),unknown_score=foreign,correct=int(best==i)))
                        points.append(dict(roi=z,session=s,identity=f,embedding=q[i].tolist()))
        return rows,points
    val,_=evaluate(splits["validation"]);test,points=evaluate(splits["test"])
    def rates(rows,t):
        return float(np.mean([r["correct"] and r["score"]>=t for r in rows])),float(np.mean([r["unknown_score"]>=t for r in rows]))
    threshold=max(np.linspace(-1,1,201),key=lambda t:(rates(val,t)[0]-rates(val,t)[1],t))
    tar,far=rates(test,threshold)
    out=Path("brain/lab/results");out.mkdir(parents=True,exist_ok=True)
    from safetensors.torch import save_file
    save_file(model.state_dict(),str(out/"vision-weights.safetensors"))
    report=dict(model="supina-vision-cnn-v0.1",run_id=os.environ.get("GITHUB_RUN_ID","local"),source="https://zenodo.org/records/7654255",license="CC BY 4.0",split_counts={k:len(v) for k,v in splits.items()},loss_curve=losses,test_top1=float(np.mean([r["correct"] for r in test])),threshold=float(threshold),test_known_accept=tar,test_simulated_unknown_accept=far,rows=test,embeddings=points,status="research_candidate",note="Small CNN trained from scratch on ROI crops, not field photos; unknown rejection simulated by excluding own identity.")
    (out/"vision.json").write_text(json.dumps(report),encoding="utf-8")
    print({k:v for k,v in report.items() if k not in ("rows","embeddings","loss_curve")},flush=True)
if __name__=="__main__": main()
