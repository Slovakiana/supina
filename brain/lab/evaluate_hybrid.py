"""Offline hybrid validation using identity-disjoint MLP training protocol.
Only public research descriptors. No production activation.
"""
import json,sys
from pathlib import Path
import numpy as np
import os
sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
from supina_brain.features import Features
from supina_brain.verify import inliers
from supina_brain.model_registry import load_metric,pair_score

def main():
    root=Path(sys.argv[1])
    model=load_metric(root/"learned-weights.npz")
    with np.load(root/"research-memory.npz",allow_pickle=False) as z:
        records={}
        for key in z.files:
            if key.endswith("/des"):
                zone,session,identity,_=key.split("/")
                records[zone,session,identity]=Features(z[key[:-3]+"xy"],z[key])
    ids=sorted({k[2] for k in records})
    ids=np.random.default_rng(42).permutation(ids)
    n=len(ids)
    val=set(ids[int(n*.6):int(n*.8)])
    test=set(ids[int(n*.8):])
    def collect(subset):
        rows=[]
        for (z,s,f),q in sorted(records.items()):
            if s=="01" or f not in subset: continue
            candidates=[]
            for g in sorted(subset):
                ref=records.get((z,"01",g))
                if ref is None: continue
                candidates.append((g,inliers(q,ref),pair_score(q.des,ref.des,model)))
            if len(candidates)>1 and any(c[0]==f for c in candidates):
                rows.append((f,candidates))
        return rows
    validation=collect(val); testing=collect(test)
    if not validation or not testing: raise ValueError("Missing validation/test queries")
    def evaluate(rows,alpha,threshold):
        accepted=wrong=correct=0
        for f,cs in rows:
            # Geometry remains a mandatory gate; neural score only reranks.
            rank=sorted(cs,key=lambda c:(-(np.log1p(c[1])+alpha*c[2]),c[0]))
            best=rank[0]
            correct+=best[0]==f
            accepted+=best[0]==f and best[1]>=threshold
            foreign=[c for c in rank if c[0]!=f][0]
            wrong+=foreign[1]>=threshold
        return dict(top1=correct/len(rows),known_accept=accepted/len(rows),simulated_unknown_accept=wrong/len(rows))
    def select(alpha):
        return max(range(8,81),key=lambda t:(lambda m:m["known_accept"]-m["simulated_unknown_accept"])(evaluate(validation,alpha,t)))
    baseline_t=select(0.)
    alpha,t=max(((a,select(a)) for a in (0.,.25,.5,1.,2.)),key=lambda p:(lambda m:m["known_accept"]-m["simulated_unknown_accept"])(evaluate(validation,*p)))
    report=dict(run_id=os.environ.get("GITHUB_RUN_ID","local"),model="geometry-mlp-hybrid-v0",status="research_candidate",validation_identities=len(val),test_identities=len(test),test_queries=len(testing),alpha=alpha,threshold=t,baseline_threshold=baseline_t,baseline=evaluate(testing,0.,baseline_t),hybrid=evaluate(testing,alpha,t),note="Same identity split as MLP; fixed first-session gallery; simulated unknown by excluding own identity. Not field-photo validation.")
    (root/"hybrid.json").write_text(json.dumps(report,indent=2),encoding="utf-8")
    print(json.dumps(report,indent=2),flush=True)
if __name__=="__main__":main()
