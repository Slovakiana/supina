"""Train a small neural correspondence scorer from measured geometric evidence.
Research only; same exploratory identity split as existing public carp benchmark.
"""
import json,sys,os
from pathlib import Path
import numpy as np
from sklearn.neural_network import MLPClassifier
from sklearn.preprocessing import StandardScaler
from sklearn.metrics import roc_auc_score
from supina_brain.features import Features
from supina_brain.verify import inliers
from supina_brain.model_registry import load_metric,pair_score

def main():
    root=Path(sys.argv[1])
    metric=load_metric(root/"learned-weights.npz")
    with np.load(root/"research-memory.npz",allow_pickle=False) as z:
        records={tuple(k.split("/")[:3]):Features(z[k[:-3]+"xy"],z[k]) for k in z.files if k.endswith("/des")}
    ids=np.random.default_rng(42).permutation(sorted({k[2] for k in records}))
    n=len(ids);splits={"train":set(ids[:int(n*.6)]),"validation":set(ids[int(n*.6):int(n*.8)]),"test":set(ids[int(n*.8):])}
    def collect(subset):
        rows=[]
        for (zone,session,fid),q in sorted(records.items()):
            if session=="01" or fid not in subset:continue
            cs=[]
            for g in sorted(subset):
                ref=records.get((zone,"01",g))
                if ref is None or min(len(q),len(ref))<8:continue
                s=inliers(q,ref)
                # Neural inputs describe evidence, not identity IDs.
                x=[np.log1p(s),s/max(1,min(len(q),len(ref))),pair_score(q.des,ref.des,metric),np.log1p(min(len(q),len(ref)))]
                cs.append((g,s,x))
            if len(cs)>1 and any(g==fid for g,_,_ in cs):rows.append((fid,cs))
        return rows
    data={s:collect(v) for s,v in splits.items()}
    train=[(x,int(g==f)) for f,cs in data["train"] for g,_,x in cs]
    X,y=map(np.array,zip(*train));scaler=StandardScaler().fit(X)
    model=MLPClassifier(hidden_layer_sizes=(16,8),random_state=42,max_iter=400,alpha=.05).fit(scaler.transform(X),y)
    def scores(rows):
        return [(f,[(g,s,float(p)) for (g,s,_),p in zip(cs,model.predict_proba(scaler.transform([x for _,_,x in cs]))[:,1])]) for f,cs in rows]
    val=scores(data["validation"]);test=scores(data["test"])
    def evaluate(rows,alpha,threshold,margin):
        correct=accepted=unknown=0
        for f,cs in rows:
            def rank(seq):return sorted(seq,key=lambda c:(-(np.log1p(c[1])+alpha*c[2]),c[0]))
            def ok(rs):
                return len(rs)>1 and rs[0][1]>=threshold and np.log1p(rs[0][1])+alpha*rs[0][2]-(np.log1p(rs[1][1])+alpha*rs[1][2])>=margin
            rs=rank(cs);correct+=rs[0][0]==f;accepted+=rs[0][0]==f and ok(rs)
            foreign=rank([c for c in cs if c[0]!=f]);unknown+=ok(foreign)
        return dict(top1=correct/len(rows),known_accept=accepted/len(rows),simulated_unknown_accept=unknown/len(rows))
    def select(alphas):
        opts=[]
        for a in alphas:
            for t in (8,12,16,20,25,30,40):
                for m in (0.,.1,.25,.5,1.):
                    v=evaluate(val,a,t,m);opts.append((v["known_accept"]-v["simulated_unknown_accept"],-v["simulated_unknown_accept"],-a,t,m,a))
        _,_,_,t,m,a=max(opts)
        return dict(alpha=a,threshold=t,margin=m,**evaluate(test,a,t,m))
    out={"model":"brain2-evidence-mlp","run_id":os.getenv("GITHUB_RUN_ID"),"test_queries":len(test),"baseline":select([0.]),"neural_candidate":select([0.,.25,.5,1.,2.]),"note":"Exploratory: existing MLP trained on same train identities, no field calibration or independent unknowns; no auto activation."}
    (root/"brain2-evidence.json").write_text(json.dumps(out,indent=2))
    np.savez(root/"brain2-evidence-weights.npz",mean=scaler.mean_,scale=scaler.scale_,**{f"weight_{i}":w for i,w in enumerate(model.coefs_)},**{f"bias_{i}":b for i,b in enumerate(model.intercepts_)})
    print(out)
if __name__=="__main__":main()
