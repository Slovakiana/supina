"""Research-only: train hypothesis network, compare with cosine-only baseline.
Encoder trained on same train identities; disjoint validation and test identities.
Repeated episodes on small held-out cohorts are correlated.
"""
import hashlib,itertools,json,sys
from pathlib import Path
import numpy as np
import torch
from safetensors.torch import load_file,save_file
from train_carp_neural import CarpEncoder
from train_vision import load
from learned_cognitive_core import EvidenceNet,features,decide

def main(folder):
    folder=Path(folder); report=json.loads((folder/"report.json").read_text())
    weight=folder/"weights.safetensors";digest=hashlib.sha256(weight.read_bytes()).hexdigest()
    if digest!=report["weight_sha256"]:raise ValueError("Parent digest mismatch")
    splits=report["split_ids"];groups=[set(splits[k]) for k in ("train","val","test")]
    if any(groups[i]&groups[j] for i in range(3) for j in range(i)):raise ValueError("Identity leakage")
    torch.manual_seed(84);torch.set_num_threads(2);rng=np.random.default_rng(84)
    encoder=CarpEncoder();encoder.load_state_dict(load_file(str(weight)),strict=True);encoder.eval()
    data=load();vectors={}
    with torch.inference_mode():
        for z in ("ROI1","ROI2"):
            for s in ("01","02","03","04"):
                for f in sum([splits[k] for k in ("train","val","test")],[]):
                    vectors[z,s,f]=encoder(torch.from_numpy(data[z,s,f]).float()[None,None]/255)[0].numpy()
    def episodes(ids,training):
        galleries=list(itertools.combinations(ids,3))
        if training:galleries=[galleries[i] for i in rng.choice(len(galleries),min(160,len(galleries)),replace=False)]
        for gallery in galleries:
            ref={z:np.stack([vectors[z,"01",f] for f in gallery]) for z in ("ROI1","ROI2")}
            for s in ("02","03","04"):
                for f in ids:
                    yield gallery,f,{z:np.clip(ref[z]@vectors[z,s,f],-1,1) for z in ref}
    train=list(episodes(splits["train"],True));val=list(episodes(splits["val"],False));test=list(episodes(splits["test"],False))
    xs=[];ys=[]
    for g,f,scores in train:
        y=[int(i==f) for i in g]
        for view in (scores,{"ROI1":scores["ROI1"]},{"ROI2":scores["ROI2"]}):
            xs.append(features(view));ys.extend(y)
    x=torch.from_numpy(np.concatenate(xs));y=torch.tensor(ys,dtype=torch.float32)
    model=EvidenceNet();opt=torch.optim.AdamW(model.parameters(),lr=.002,weight_decay=.01)
    loss_fn=torch.nn.BCEWithLogitsLoss(pos_weight=(1-y).sum()/y.sum())
    history=[]
    for epoch in range(20):
        losses=[]
        for ix in torch.randperm(len(x)).split(512):
            opt.zero_grad();loss=loss_fn(model(x[ix]),y[ix]);loss.backward();opt.step();losses.append(loss.item())
        history.append(float(np.mean(losses)));print("epoch",epoch+1,history[-1],flush=True)
    model.eval()
    def predictions(episodes,learned):
        rows=[]
        for g,f,s in episodes:
            if learned:
                with torch.inference_mode():
                    a=torch.sigmoid(model(torch.from_numpy(features({"ROI1":s["ROI1"]})))).numpy()
                    b=torch.sigmoid(model(torch.from_numpy(features(s)))).numpy()
            else:a=(s["ROI1"]+1)/2;b=((s["ROI1"]+s["ROI2"])/2+1)/2
            ia,ib=int(a.argmax()),int(b.argmax())
            rows.append((f in g,g[ia]==f,float(a[ia]),g[ib]==f,float(b[ib]),f))
        return rows
    def metrics(rows,t1,t2):
        a=np.array([r[:5] for r in rows],dtype=float);known=a[:,0].astype(bool)
        first=a[:,2]>=t1;second=(~first)&(a[:,4]>=t2);accepted=first|second
        correct=(first&a[:,1].astype(bool))|(second&a[:,3].astype(bool))
        return dict(known_correct_accept=float(correct[known].mean()),known_wrong_accept=float((accepted&~correct)[known].mean()),unknown_accept=float(accepted[~known].mean()),second_region_requested=float((~first).mean()),unknown_accepted_identities=len({r[5] for i,r in enumerate(rows) if not known[i] and accepted[i]}),known_queries=int(known.sum()),unknown_queries=int((~known).sum()))
    result={}
    for name in ("cosine_baseline","learned_evidence"):
        v=predictions(val,name=="learned_evidence");t=predictions(test,name=="learned_evidence")
        options=[]
        for t1,t2 in itertools.product(np.r_[np.linspace(0,1,41),1.01],repeat=2):
            m=metrics(v,t1,t2)
            if m["unknown_accept"]<=.05 and m["known_wrong_accept"]<=.05:
                options.append((m["known_correct_accept"],-m["unknown_accept"],-m["known_wrong_accept"],-m["second_region_requested"],float(t1),float(t2)))
        t1,t2=max(options)[-2:]
        result[name]=dict(first_threshold=t1,second_threshold=t2,validation=metrics(v,t1,t2),test=metrics(t,t1,t2))
    out=Path("brain/lab/results/cognitive-evidence-v1");out.mkdir(parents=True,exist_ok=True)
    file=out/"evidence.safetensors";save_file(model.state_dict(),str(file))
    # Confirm actual serialized model can be reloaded and used by controller.
    reload=EvidenceNet();reload.load_state_dict(load_file(str(file)),strict=True);reload.eval()
    g,f,s=test[0];policy=result["learned_evidence"]
    a=decide(reload,g,{"ROI1":s["ROI1"]},policy["first_threshold"])
    b=decide(reload,g,s,policy["second_threshold"])
    assert not a["automatic_identity_write"] and not b["automatic_identity_write"]
    payload=dict(status="research_only",encoder_digest=digest,evidence_digest=hashlib.sha256(file.read_bytes()).hexdigest(),parameters=sum(p.numel() for p in model.parameters()),train_episodes=len(train),val_episodes=len(val),test_episodes=len(test),history=history,results=result,example_actions=[a["action"],b["action"]],note="Paired controlled ROI regions, assumed available on request. Thresholds selected only on validation, same six previously used test identities. Neural scores are not calibrated probabilities. Action controller is rule based; no field deployment.")
    (out/"report.json").write_text(json.dumps(payload,indent=2))
    print(json.dumps({k:v for k,v in payload.items() if k!="history"}),flush=True)
if __name__=="__main__":main(sys.argv[1])
