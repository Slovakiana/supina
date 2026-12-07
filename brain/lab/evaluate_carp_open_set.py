"""Small controlled-ROI open-set experiment; never promotes a model."""
import hashlib,json,itertools,sys
from pathlib import Path
import numpy as np
import torch
from safetensors.torch import load_file
from train_carp_neural import CarpEncoder
from train_vision import load

def main(folder):
    folder=Path(folder)
    report=json.loads((folder/"report.json").read_text())
    weight=folder/"weights.safetensors"
    if hashlib.sha256(weight.read_bytes()).hexdigest()!=report["weight_sha256"]:raise ValueError("Weight digest mismatch")
    splits=report["split_ids"]
    assert not(set(splits["train"])&set(splits["val"]) or set(splits["train"])&set(splits["test"]) or set(splits["val"])&set(splits["test"]))
    torch.set_num_threads(2)
    model=CarpEncoder();model.load_state_dict(load_file(str(weight)),strict=True);model.eval()
    data=load()
    def cases(ids):
        # Exhaustive 3 known / 3 unknown gallery partitions; repeated identities
        # are correlated, not independent samples for confidence intervals.
        assert len(ids)==6
        rows=[]
        for zone in ("ROI1","ROI2"):
            with torch.inference_mode():
                vectors={s:model(torch.tensor(np.stack([data[zone,s,f] for f in ids])).float()[:,None]/255).numpy() for s in ("01","02","03","04")}
            for known in itertools.combinations(range(6),3):
                for session in ("02","03","04"):
                    scores=vectors[session]@vectors["01"][list(known)].T
                    for i,f in enumerate(ids):
                        rank=np.argsort(-scores[i],kind="stable")
                        first,second=rank[:2]
                        rows.append(dict(identity=f,region=zone,session=session,known=i in known,correct=known[first]==i,score=float(scores[i,first]),margin=float(scores[i,first]-scores[i,second])))
        return rows
    val=cases(splits["val"]);test=cases(splits["test"])
    def rates(rows,t,m):
        known=[r for r in rows if r["known"]];unknown=[r for r in rows if not r["known"]]
        accept=lambda r:r["score"]>=t and r["margin"]>=m
        return dict(known_correct_accept=float(np.mean([accept(r) and r["correct"] for r in known])),known_wrong_accept=float(np.mean([accept(r) and not r["correct"] for r in known])),unknown_accept=float(np.mean([accept(r) for r in unknown])),unknown_identities=len({r["identity"] for r in unknown}),unknown_accepted_identities=len({r["identity"] for r in unknown if accept(r)}),known_queries=len(known),unknown_queries=len(unknown))
    # Freeze selection using validation only; an abstain-all rule is allowed.
    def choose(margins):
        candidates=[]
        for t in np.r_[np.linspace(-1,1,81),1.01]:
            for m in margins:
                r=rates(val,t,m)
                if r["unknown_accept"]<=.05 and r["known_wrong_accept"]<=.05:
                    candidates.append((r["known_correct_accept"],-r["unknown_accept"],-r["known_wrong_accept"],float(t),float(m)))
        return max(candidates)[-2:]
    results={}
    for name,margins in [("similarity_only",[0.]),("similarity_and_margin",np.linspace(0,.5,21))]:
        t,m=choose(margins)
        results[name]=dict(threshold=t,margin=m,validation=rates(val,t,m),test=rates(test,t,m))
    out=dict(status="research_only",model_digest=report["weight_sha256"],results=results,note="Repeated partitions of six held-out identities; correlated queries, not independent evidence. Controlled crops only. Test cohort reused from V1, no production approval.")
    (folder/"open-set.json").write_text(json.dumps(out,indent=2))
    print(json.dumps(out),flush=True)
if __name__=="__main__":main(sys.argv[1])
