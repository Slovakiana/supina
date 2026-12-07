"""End-to-end research verification, separate from the training process."""
import hashlib
import json
import sys
import tempfile
from pathlib import Path
import numpy as np
import torch
from safetensors.torch import load_file
from train_carp_neural import CarpEncoder
from train_vision import load
from carp_neural_store import NeuralStore

def main(folder):
    torch.set_num_threads(2)
    folder=Path(folder)
    report=json.loads((folder/"report.json").read_text())
    weight=folder/"weights.safetensors"
    digest=hashlib.sha256(weight.read_bytes()).hexdigest()
    if digest!=report["weight_sha256"]:raise ValueError("Weight digest mismatch")
    splits=report["split_ids"]
    groups=[set(splits[k]) for k in ("train","val","test")]
    if any(groups[i]&groups[j] for i in range(3) for j in range(i)):raise ValueError("Identity leakage")
    model=CarpEncoder()
    model.load_state_dict(load_file(str(weight)),strict=True)
    model.eval()
    data=load()
    ids=splits["test"]
    tmp=tempfile.TemporaryDirectory()
    db=Path(tmp.name)/'memory.sqlite'
    memory=NeuralStore(db,digest)
    def embedding(key):
        with torch.inference_mode():
            x=torch.from_numpy(data[key]).float()[None,None]/255
            return model(x)[0].numpy()
    for zone in ("ROI1","ROI2"):
        for identity in ids:
            memory.remember("research",identity,f"{zone}/01/{identity}",zone,embedding((zone,"01",identity)),confirmed=True)
    del memory
    memory=NeuralStore(db,digest)
    rows=[]
    for zone in ("ROI1","ROI2"):
        for session in ("02","03","04"):
            for identity in ids:
                result=memory.search('research',embedding((zone,session,identity)),zone)
                best=result["candidates"][0]
                rows.append(dict(region=zone,session=session,identity=identity,predicted=best["identity"],score=best["cosine_similarity"],correct=best["identity"]==identity))
    top1=float(np.mean([r["correct"] for r in rows]))
    if len(rows)!=report["test_queries"] or abs(top1-report["test_top1"])>1e-6:
        raise AssertionError("Reloaded model ranking differs from training report")
    output=dict(status="verified_persistent_pipeline",model_digest=digest,test_identities=len(ids),reference_embeddings=len(ids)*2,queries=len(rows),top1=top1,rows=rows,automatic_identity_write=False,note="Same held-out controlled ROI test cohort as training report, not independent field validation.")
    (folder/"persistent-verification.json").write_text(json.dumps(output,indent=2))
    print({k:v for k,v in output.items() if k!="rows"},flush=True)
    tmp.cleanup()

if __name__=="__main__":main(sys.argv[1])
