"""Controlled continual learning: new identities hidden during initial training.
No production training or independent field validation.
"""
import copy,hashlib,json,sys
from pathlib import Path
import numpy as np
import torch
from torch.nn import functional as F
from safetensors.torch import save_file
from train_carp_neural import CarpEncoder,contrastive
from train_vision import load

def main(folder):
    torch.manual_seed(101);torch.set_num_threads(2)
    report=json.loads((Path(folder)/"report.json").read_text())
    splits=report["split_ids"];train=list(splits["train"]);val=list(splits["val"]);test=list(splits["test"])
    if len(train)!=18 or len(val)!=6 or len(test)!=6 or len(set(train+val+test))!=30:
        raise ValueError("Unexpected identity split")
    old=train[:12];new=train[12:];data=load();zones=("ROI1","ROI2")
    fit_sessions=("01","02","03")
    def tensor(keys):
        return torch.tensor(np.stack([data[k] for k in keys]),dtype=torch.float32)[:,None]/255
    def augment(x):
        n=len(x);a=torch.eye(2,3).repeat(n,1,1)
        a[:,:,:2]+=torch.randn(n,2,2)*.035;a[:,:,2]=torch.rand(n,2)*.12-.06
        x=F.grid_sample(x,F.affine_grid(a,x.shape,align_corners=False),padding_mode="reflection",align_corners=False)
        return (x*(.8+.4*torch.rand(n,1,1,1))+.12*torch.rand(n,1,1,1)-.06).clamp(0,1)
    def evaluate(model,group,query_sessions):
        model.eval();correct=0;total=0
        with torch.inference_mode():
            for z in zones:
                ref=model(tensor([(z,"01",f) for f in group]))
                for s in query_sessions:
                    q=model(tensor([(z,s,f) for f in group]))
                    correct+=int(((q@ref.T).argmax(1)==torch.arange(len(group))).sum())
                    total+=len(group)
        return dict(correct=correct,queries=total,top1=correct/total)
    def train_stage(model,mode,epochs,seed,lr):
        rng=np.random.default_rng(seed);torch.manual_seed(seed)
        opt=torch.optim.AdamW(model.parameters(),lr=lr,weight_decay=.01)
        history=[]
        for epoch in range(epochs):
            model.train();losses=[]
            for _ in range(12):
                z=str(rng.choice(zones))
                if mode=="initial":group=list(rng.choice(old,6,replace=False))
                elif mode=="new_only":group=list(rng.permutation(new))
                else:group=list(rng.choice(old,3,replace=False))+list(rng.choice(new,3,replace=False))
                keys=[(z,s,f) for f in group for s in rng.choice(fit_sessions,2,replace=False)]
                labels=torch.arange(len(group)).repeat_interleave(2)
                opt.zero_grad();loss=contrastive(model(augment(tensor(keys))),labels);loss.backward();opt.step();losses.append(loss.item())
            history.append(dict(epoch=epoch+1,loss=float(np.mean(losses))))
            print(mode,history[-1],flush=True)
        return history
    model=CarpEncoder();initial_history=train_stage(model,"initial",25,101,.0005)
    # No new identities or session 04 are used to optimize the initial weights.
    parent=copy.deepcopy(model.state_dict())
    out=Path("brain/lab/results/continual-carp-v1");out.mkdir(parents=True,exist_ok=True)
    save_file(parent,str(out/"initial.safetensors"))
    def metrics(model):
        return dict(old=evaluate(model,old,["04"]),new=evaluate(model,new,["04"]),
                    combined=evaluate(model,old+new,["04"]),validation=evaluate(model,val,["02","03","04"]),
                    test=evaluate(model,test,["02","03","04"]))
    results={"initial":dict(metrics=metrics(model),history=initial_history)}
    for mode in ("new_only","replay"):
        model=CarpEncoder();model.load_state_dict(parent)
        history=train_stage(model,mode,15,102,.0002)
        file=out/(mode+".safetensors");save_file(model.state_dict(),str(file))
        results[mode]=dict(metrics=metrics(model),history=history,digest=hashlib.sha256(file.read_bytes()).hexdigest())
    # No model selected on test; compare fixed final checkpoints.
    for mode in ("new_only","replay"):
        results[mode]["old_change"]=results[mode]["metrics"]["old"]["top1"]-results["initial"]["metrics"]["old"]["top1"]
        results[mode]["new_change"]=results[mode]["metrics"]["new"]["top1"]-results["initial"]["metrics"]["new"]["top1"]
    payload=dict(status="research_only",old_ids=old,new_ids=new,validation_ids=val,test_ids=test,
                 fit_sessions=fit_sessions,results=results,note="Simulated arrival of six distinct carp identities from existing dataset. Initial model trained from scratch only on 12 old identities. New-only and replay receive equal optimization steps and equal batch size. Session 04 excluded from optimization. Fixed final checkpoints; no automatic deployment. Small controlled ROI data, reused external test cohort.")
    (out/"report.json").write_text(json.dumps(payload,indent=2))
    print(json.dumps({k:{kk:vv for kk,vv in v.items() if kk!="history"} for k,v in results.items()}),flush=True)
if __name__=="__main__":main(sys.argv[1])
