"""Replay the same held-out episodes through the real persistent-memory agent."""
import hashlib,itertools,json,sys,tempfile
from pathlib import Path
import torch
from safetensors.torch import load_file
from train_carp_neural import CarpEncoder
from train_vision import load
from carp_neural_store import NeuralStore
from cognitive_agent import CognitiveAgent

def main(encoder_folder,evidence_folder):
    folder=Path(encoder_folder);report=json.loads((folder/"report.json").read_text())
    weight=folder/"weights.safetensors";digest=hashlib.sha256(weight.read_bytes()).hexdigest()
    if digest!=report["weight_sha256"]:raise ValueError("Encoder digest mismatch")
    torch.set_num_threads(2)
    encoder=CarpEncoder();encoder.load_state_dict(load_file(str(weight)),strict=True);encoder.eval()
    data=load();ids=report["split_ids"]["test"];vectors={}
    with torch.inference_mode():
        for z in ("ROI1","ROI2"):
            for s in ("01","02","03","04"):
                for f in ids:
                    vectors[z,s,f]=encoder(torch.from_numpy(data[z,s,f]).float()[None,None]/255)[0].numpy()
    counts=dict(known=0,unknown=0,correct=0,wrong=0,unknown_accept=0,second=0)
    with tempfile.TemporaryDirectory() as tmp:
        db=Path(tmp)/"memory.sqlite"
        for index,gallery in enumerate(itertools.combinations(ids,3)):
            owner=f"episode-{index}"
            store=NeuralStore(db,digest)
            for z in ("ROI1","ROI2"):
                for f in gallery:
                    store.remember(owner,f,f"{z}/{f}",z,vectors[z,"01",f],confirmed=True)
            del store
            store=NeuralStore(db,digest)
            agent=CognitiveAgent(store,evidence_folder)
            for s in ("02","03","04"):
                for f in ids:
                    result=agent.assess(owner,{"ROI1":vectors["ROI1",s,f]})
                    if result["action"]=="request_other_region":
                        counts["second"]+=1
                        result=agent.assess(owner,{z:vectors[z,s,f] for z in ("ROI1","ROI2")})
                    assert not result["automatic_identity_write"]
                    predicted=result["proposed_identity"]
                    if f in gallery:
                        counts["known"]+=1
                        counts["correct"]+=int(predicted==f)
                        counts["wrong"]+=int(predicted is not None and predicted!=f)
                    else:
                        counts["unknown"]+=1
                        counts["unknown_accept"]+=int(predicted is not None)
        assert agent.assess("empty-owner",{"ROI1":vectors["ROI1","02",ids[0]]})["action"]=="request_manual_review"
    actual=dict(known_correct_accept=counts["correct"]/counts["known"],known_wrong_accept=counts["wrong"]/counts["known"],unknown_accept=counts["unknown_accept"]/counts["unknown"],second_region_requested=counts["second"]/(counts["known"]+counts["unknown"]))
    expected=json.loads((Path(evidence_folder)/"report.json").read_text())["results"]["learned_evidence"]["test"]
    for k,v in actual.items():
        if abs(v-expected[k])>1e-6:raise AssertionError(f"Pipeline disagreement: {k}: {v} vs {expected[k]}")
    out=dict(status="verified_research_agent",counts=counts,metrics=actual,encoder_digest=digest,note="Same small controlled test cohort, no field validation. Request for another ROI is rule based; ranking is learned. No automatic writes.")
    (Path(evidence_folder)/"agent-verification.json").write_text(json.dumps(out,indent=2))
    print(json.dumps(out),flush=True)
if __name__=="__main__":main(sys.argv[1],sys.argv[2])
