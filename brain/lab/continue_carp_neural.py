"""Carp-only learned pixel encoder. Research candidate, never auto-deployed."""
import json, os, copy, hashlib, sys
from safetensors.torch import load_file
from pathlib import Path
import numpy as np
import torch
from torch import nn
import torch.nn.functional as F
from train_vision import load
from safetensors.torch import save_file

class CarpEncoder(nn.Module):
    def __init__(self):
        super().__init__()
        layers=[]
        for a,b,stride in [(1,24,1),(24,24,2),(24,48,1),(48,48,2),(48,64,1),(64,64,2)]:
            layers.extend([nn.Conv2d(a,b,3,stride,1,bias=False),nn.GroupNorm(8,b),nn.SiLU()])
        self.backbone=nn.Sequential(*layers)
        self.head=nn.Sequential(nn.AdaptiveAvgPool2d((4,5)),nn.Flatten(),nn.Linear(1280,256))
    def forward(self,x):
        return F.normalize(self.head(self.backbone(x)),dim=1)

def contrastive(z,labels):
    logits=z@z.T/.1
    eye=torch.eye(len(z),dtype=torch.bool,device=z.device)
    positives=(labels[:,None]==labels[None,:]) & ~eye
    logp=logits-torch.logsumexp(logits.masked_fill(eye,-torch.inf),dim=1,keepdim=True)
    return -(logp.masked_fill(~positives,0).sum(1)/positives.sum(1)).mean()

def main():
    torch.manual_seed(73); torch.set_num_threads(2)
    rng=np.random.default_rng(73)
    data=load()
    sessions=("01","02","03","04"); zones=("ROI1","ROI2")
    ids=sorted({k[2] for k in data if all((z,s,k[2]) in data for z in zones for s in sessions)})
    if len(ids)<25: raise ValueError("Insufficient identities")
    ids=list(rng.permutation(ids)); n=len(ids)
    splits={"train":ids[:n-12],"val":ids[n-12:n-6],"test":ids[n-6:]}
    def tensor(keys):
        return torch.tensor(np.stack([data[k] for k in keys]),dtype=torch.float32).unsqueeze(1)/255
    def augment(x):
        n=len(x); a=torch.eye(2,3).repeat(n,1,1)
        a[:,:,:2]+=torch.randn(n,2,2)*.035
        a[:,:,2]=torch.rand(n,2)*.12-.06
        x=F.grid_sample(x,F.affine_grid(a,x.shape,align_corners=False),padding_mode="reflection",align_corners=False)
        return (x*(.8+.4*torch.rand(n,1,1,1))+.12*torch.rand(n,1,1,1)-.06).clamp(0,1)
    parent=Path(sys.argv[1])
    previous=json.loads((parent/"report.json").read_text())
    weight=parent/"weights.safetensors"
    digest=hashlib.sha256(weight.read_bytes()).hexdigest()
    if digest!=previous["weight_sha256"] or splits!=previous["split_ids"]:raise ValueError("Parent weights or identity split mismatch")
    model=CarpEncoder();model.load_state_dict(load_file(str(weight)),strict=True)
    opt=torch.optim.AdamW(model.parameters(),lr=.0001,weight_decay=.01)
    def evaluate(group):
        model.eval(); rows=[]
        with torch.no_grad():
            for z in zones:
                # Cross-session only; no same-image references.
                ref=model(tensor([(z,"01",f) for f in group]))
                for s in sessions[1:]:
                    scores=(model(tensor([(z,s,f) for f in group]))@ref.T).numpy()
                    for i,f in enumerate(group):
                        j=int(scores[i].argmax())
                        rows.append(dict(roi=z,session=s,identity=f,correct=j==i,score=float(scores[i,j]),unknown_score=float(np.delete(scores[i],i).max())))
        return rows
    def top(rows):return float(np.mean([r["correct"] for r in rows]))
    initial=top(evaluate(splits["val"])); best=initial; weights=copy.deepcopy(model.state_dict()); history=[]
    for epoch in range(15):
        model.train(); losses=[]
        for _ in range(12):
            z=str(rng.choice(zones)); group=list(rng.choice(splits["train"],8,replace=False))
            keys=[(z,s,f) for f in group for s in rng.choice(sessions,2,replace=False)]
            labels=torch.arange(len(group)).repeat_interleave(2)
            opt.zero_grad(); loss=contrastive(model(augment(tensor(keys))),labels)
            loss.backward();opt.step();losses.append(loss.item())
        val=top(evaluate(splits["val"]))
        history.append(dict(epoch=epoch+1,loss=float(np.mean(losses)),validation_top1=val))
        print(history[-1],flush=True)
        if val>best:best=val;weights=copy.deepcopy(model.state_dict())
    model.load_state_dict(weights)
    val=evaluate(splits["val"]);test=evaluate(splits["test"])
    def rates(rows,t):
        return float(np.mean([r["correct"] and r["score"]>=t for r in rows])),float(np.mean([r["unknown_score"]>=t for r in rows]))
    threshold=float(max(np.linspace(-1,1,401),key=lambda t:(rates(val,t)[0]-rates(val,t)[1],t)))
    tar,far=rates(test,threshold)
    out=Path("brain/lab/results/carp-neural-continued-v1");out.mkdir(parents=True,exist_ok=True)
    file=out/"weights.safetensors";save_file(model.state_dict(),str(file))
    report=dict(model="carp-neural-continued-v1",parent_digest=digest,improved_validation=best>initial,status="research_only",source="https://doi.org/10.5281/zenodo.7654255",license="CC BY 4.0",authors="Bartunek and Cisar",split_ids=splits,photos=len(ids)*8,parameters=sum(p.numel() for p in model.parameters()),embedding_dimensions=256,initial_validation_top1=initial,validation_top1=best,test_top1=top(test),test_queries=len(test),threshold=threshold,test_known_accept=tar,test_simulated_unknown_accept=far,weight_sha256=hashlib.sha256(file.read_bytes()).hexdigest(),history=history,test_rows=test,note="Continued training on the same training identities, not new data or continual learning in production. Parent retained if no validation improvement. Reused test cohort, research only.")
    (out/"report.json").write_text(json.dumps(report,indent=2))
    print({k:v for k,v in report.items() if k not in ("history","test_rows","split_ids")},flush=True)
if __name__=="__main__":main()
