"""Train on an audited local manifest of new carp ROI crops.
No new data is invented. Candidate output is never activated automatically.
"""
import argparse,copy,hashlib,itertools,json,os
from pathlib import Path
import cv2,numpy as np,torch
from safetensors.torch import load_file,save_file
from train_carp_neural import CarpEncoder,contrastive
from train_vision import load
from carp_training_manifest import admit
from brain_runtime import DIGEST

REGIONS=("ROI1","ROI2")
THRESHOLD=.575

def new_data(manifest,root):
    admit(manifest,root)
    rows=json.loads(Path(manifest).read_text())
    if len(rows)>1000:raise ValueError("Maximum 1000 new ROI images per cycle")
    root=Path(root).resolve()
    data={};splits={s:set() for s in ("train","validation","test")}
    sides={r["side"] for r in rows}
    if len(sides)!=1:raise ValueError("One anatomically aligned side per learning cycle")
    for r in rows:
        z=r.get("region")
        if z not in REGIONS:raise ValueError("Each image requires ROI1 or ROI2")
        file=(root/r["file"]).resolve()
        if not file.is_relative_to(root) or file.stat().st_size>15*1024*1024:raise ValueError("Invalid source")
        raw=file.read_bytes()
        if hashlib.sha256(raw).hexdigest()!=r["sha256"]:raise ValueError("Image changed")
        image=cv2.imdecode(np.frombuffer(raw,np.uint8),cv2.IMREAD_GRAYSCALE)
        if image is None or image.size>25000000:raise ValueError("Invalid image")
        key=(z,r["capture_event"],r["identity"])
        if key in data:raise ValueError("Duplicate event/region/identity")
        data[key]=cv2.resize(image,(160,128),interpolation=cv2.INTER_AREA)
        splits[r["split"]].add(r["identity"])
    events={}
    for s,ids in splits.items():
        if len(ids)<6:raise ValueError("At least six distinct identities per split required")
        for f in ids:
            common=set.intersection(*[{event for z0,event,f0 in data if z0==z and f0==f} for z in REGIONS])
            if len(common)<2:raise ValueError("Each fish needs both regions in at least two distinct capture events")
            events[f]=sorted(common)
    return data,{s:sorted(ids) for s,ids in splits.items()},events

def tensor(data,keys):
    return torch.tensor(np.stack([data[k] for k in keys]),dtype=torch.float32)[:,None]/255

def metrics(model,data,ids,events):
    # Fixed disjoint 3 known/3 unknown subsets, rotated in blocks; no correlated
    # episode count is described as independent identity count.
    model.eval()
    counts=dict(known=0,unknown=0,correct=0,wrong=0,unknown_accept=0)
    with torch.inference_mode():
        vectors={}
        for f in ids:
            for z in REGIONS:
                for e in events[f]:
                    vectors[z,e,f]=model(tensor(data,[(z,e,f)]))[0].numpy()
        # Multiple disjoint blocks; use all identities, final remainder rotates into final block.
        blocks=[ids[i:i+6] for i in range(0,len(ids),6)]
        if len(blocks[-1])<6:blocks[-1]=ids[-6:]
        for block in blocks:
            for gallery,unknown in ((block[:3],block[3:]),(block[3:],block[:3])):
                for z in REGIONS:
                    refs=np.stack([vectors[z,events[f][0],f] for f in gallery])
                    for f in gallery+unknown:
                        for e in events[f][1:]:
                            scores=refs@vectors[z,e,f];i=int(scores.argmax())
                            accepted=float(scores[i])>=THRESHOLD
                            if f in gallery:
                                counts["known"]+=1
                                counts["correct"]+=int(accepted and gallery[i]==f)
                                counts["wrong"]+=int(accepted and gallery[i]!=f)
                            else:
                                counts["unknown"]+=1;counts["unknown_accept"]+=int(accepted)
    return dict(counts=counts,known_correct_accept=counts["correct"]/counts["known"],known_wrong_accept=counts["wrong"]/counts["known"],unknown_accept=counts["unknown_accept"]/counts["unknown"],identities=len(ids))

def no_regression(before,after):
    return after["known_correct_accept"]>=before["known_correct_accept"] and after["known_wrong_accept"]<=before["known_wrong_accept"] and after["unknown_accept"]<=before["unknown_accept"]

def learn(weights,manifest,root,out,audit_reference,on_epoch=None):
    if not audit_reference.strip():raise ValueError("Independent human audit reference required")
    weights=Path(weights);manifest=Path(manifest);out=Path(out)
    if out.exists():raise ValueError("Candidate directory must not exist")
    manifest_digest=hashlib.sha256(manifest.read_bytes()).hexdigest()
    fresh,splits,events=new_data(manifest,root)
    if hashlib.sha256(manifest.read_bytes()).hexdigest()!=manifest_digest:raise ValueError("Manifest changed")
    parent=weights/"weights.safetensors"
    if hashlib.sha256(parent.read_bytes()).hexdigest()!=DIGEST:raise ValueError("Unsupported parent encoder")
    report=json.loads((weights/"report.json").read_text())
    if report["weight_sha256"]!=DIGEST:raise ValueError("Report mismatch")
    old_ids=report["split_ids"]
    old=load()
    if set().union(*map(set,old_ids.values()))&set().union(*map(set,splits.values())):
        raise ValueError("Identity namespace overlaps original data")
    torch.manual_seed(131);torch.set_num_threads(2);rng=np.random.default_rng(131)
    model=CarpEncoder();model.load_state_dict(load_file(str(parent)),strict=True)
    old_events={f:["01","02","03","04"] for f in old_ids["val"]}
    base_old=metrics(model,old,old_ids["val"],old_events)
    base_new=metrics(model,fresh,splits["validation"],events)
    best=None;best_score=base_new["known_correct_accept"];history=[]
    opt=torch.optim.AdamW(model.parameters(),lr=.0001,weight_decay=.01)
    for epoch in range(10):
        model.train();losses=[]
        for _ in range(12):
            z=str(rng.choice(REGIONS))
            old_group=list(rng.choice(old_ids["train"],4,replace=False))
            new_group=list(rng.choice(splits["train"],4,replace=False))
            old_keys=[(z,s,f) for f in old_group for s in rng.choice(["01","02","03","04"],2,replace=False)]
            new_keys=[(z,s,f) for f in new_group for s in rng.choice(events[f],2,replace=False)]
            x=torch.cat([tensor(old,old_keys),tensor(fresh,new_keys)])
            labels=torch.arange(8).repeat_interleave(2)
            opt.zero_grad();loss=contrastive(model(x),labels);loss.backward();opt.step();losses.append(loss.item())
        m_old=metrics(model,old,old_ids["val"],old_events);m_new=metrics(model,fresh,splits["validation"],events)
        row=dict(epoch=epoch+1,loss=float(np.mean(losses)),old_validation=m_old,new_validation=m_new)
        history.append(row);print(json.dumps(row),flush=True)
        if on_epoch is not None:on_epoch(row)
        if no_regression(base_old,m_old) and no_regression(base_new,m_new) and m_new["known_correct_accept"]>best_score:
            best=copy.deepcopy(model.state_dict());best_score=m_new["known_correct_accept"]
    # Independent new-data test is only evaluated after validation selection.
    model.load_state_dict(load_file(str(parent)),strict=True)
    test_parent=metrics(model,fresh,splits["test"],events)
    result=dict(status="retained_parent",parent_digest=DIGEST,manifest_sha256=manifest_digest,source_audit_reference=audit_reference,old_validation_baseline=base_old,new_validation_baseline=base_new,test_parent=test_parent,history=history,automatic_activation=False,notes="New identities must be audited as distinct from the original dataset; software cannot verify biological identity or consent. Fixed three-reference open-set protocol. No production authorization.")
    out.mkdir(parents=True,exist_ok=False)
    if best is not None:
        model.load_state_dict(best);test=metrics(model,fresh,splits["test"],events)
        result["test_candidate"]=test
        if no_regression(test_parent,test):
            file=out/"candidate.safetensors";save_file(model.state_dict(),str(file))
            result.update(status="candidate_saved_for_manual_review",candidate_digest=hashlib.sha256(file.read_bytes()).hexdigest())
        else:result["reason"]="new_test_regression"
    else:result["reason"]="no_validation_gain_without_regression"
    (out/"report.json").write_text(json.dumps(result,indent=2))
    print(json.dumps({k:v for k,v in result.items() if k!="history"}),flush=True)
    return result

def main():
    p=argparse.ArgumentParser(description="Learn from audited new carp experiences")
    p.add_argument("--weights",required=True);p.add_argument("--manifest",required=True);p.add_argument("--images",required=True);p.add_argument("--out",required=True);p.add_argument("--audit-reference",required=True)
    a=p.parse_args();learn(a.weights,a.manifest,a.images,a.out,a.audit_reference)
if __name__=="__main__":main()
