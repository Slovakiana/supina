"""Learn a small neural metric from RootSIFT aggregates, not raw images.
Identity-disjoint train/validation/test, fixed session-01 gallery.
CPU research baseline; never auto-promotes a production model.
"""
import json
import sys
from pathlib import Path
import numpy as np
from sklearn.neural_network import MLPClassifier
from sklearn.preprocessing import StandardScaler
from sklearn.metrics import roc_auc_score

def train(path,out):
    with np.load(path,allow_pickle=False) as archive:
        samples={}
        for key in archive.files:
            if not key.endswith("/des"): continue
            zone,session,identity,_=key.split("/")
            d=archive[key].astype(np.float32)
            if d.ndim!=2 or d.shape[1]!=128 or not len(d): raise ValueError("Invalid descriptor")
            samples[zone,session,identity]=np.concatenate([d.mean(0),d.std(0)])
    identities=sorted({k[2] for k in samples})
    if len(identities)<15: raise ValueError("Need at least 15 identities")
    rng=np.random.default_rng(42)
    ids=rng.permutation(identities)
    n=len(ids)
    splits={"train":set(ids[:int(n*.6)]),"validation":set(ids[int(n*.6):int(n*.8)]),"test":set(ids[int(n*.8):])}
    def pairs(subset):
        x=[]; y=[]; meta=[]
        for (z,s,f),q in sorted(samples.items()):
            if s=="01" or f not in subset: continue
            for (zz,ss,g),ref in sorted(samples.items()):
                if zz!=z or ss!="01" or g not in subset: continue
                x.append(np.abs(q-ref)); y.append(int(f==g)); meta.append((z,s,f,g))
        return np.asarray(x),np.asarray(y),meta
    x,y,_=pairs(splits["train"])
    pos=np.flatnonzero(y==1); neg=np.flatnonzero(y==0)
    keep=rng.permutation(np.r_[pos,rng.choice(neg,min(len(neg),3*len(pos)),replace=False)])
    scale=StandardScaler().fit(x[keep])
    model=MLPClassifier(hidden_layer_sizes=(64,32),max_iter=150,random_state=42,alpha=.01)
    model.fit(scale.transform(x[keep]),y[keep])
    def scores(subset):
        a,b,m=pairs(subset)
        return model.predict_proba(scale.transform(a))[:,1],b,m,-np.linalg.norm(a,axis=1)
    v,vy,_,_=scores(splits["validation"])
    threshold=max(np.linspace(0,1,101),key=lambda t:((v[vy==1]>=t).mean()-(v[vy==0]>=t).mean(),t))
    p,ty,meta,baseline=scores(splits["test"])
    def top1(values):
        groups={}
        for i,(z,s,f,g) in enumerate(meta):
            groups.setdefault((z,s,f),[]).append(i)
        return float(np.mean([ty[max(ix,key=lambda i:values[i])] for ix in groups.values()]))
    report={"model":"rootsift-pair-mlp-v1","split_counts":{k:len(v) for k,v in splits.items()},
      "sample_count":len(samples),"train_pairs":len(keep),"test_pairs":len(ty),
      "test_top1":top1(p),"baseline_top1":top1(baseline),"test_pair_auc":float(roc_auc_score(ty,p)),
      "baseline_pair_auc":float(roc_auc_score(ty,baseline)),
      "validation_threshold":float(threshold),"test_pair_true_accept":float((p[ty==1]>=threshold).mean()),
      "test_pair_false_accept":float((p[ty==0]>=threshold).mean()),"loss_curve":[float(v) for v in model.loss_curve_],
      "status":"research_candidate","note":"Pair-level false acceptance is not gallery-level unknown rejection. This MLP learns aggregated descriptors, not pixels."}
    out.mkdir(parents=True,exist_ok=True)
    arrays={"mean":scale.mean_,"scale":scale.scale_}
    for i,(w,b) in enumerate(zip(model.coefs_,model.intercepts_)):
        arrays["weight_"+str(i)]=w; arrays["bias_"+str(i)]=b
    np.savez_compressed(out/"learned-weights.npz",**arrays)
    (out/"learning.json").write_text(json.dumps(report,indent=2),encoding="utf-8")
    print(json.dumps({k:v for k,v in report.items() if k!="loss_curve"},indent=2),flush=True)

if __name__=="__main__":
    train(Path(sys.argv[1]),Path(sys.argv[2]))
