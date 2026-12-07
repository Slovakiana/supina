"""Bounded research agent. Requires manually aligned ROI inputs, exact 3-ID gallery."""
import hashlib,json
from pathlib import Path
import numpy as np
from safetensors.torch import load_file
from learned_cognitive_core import EvidenceNet,decide

class CognitiveAgent:
    def __init__(self,store,folder):
        folder=Path(folder)
        report=json.loads((folder/"report.json").read_text())
        file=folder/"evidence.safetensors"
        if store.digest!=report["encoder_digest"] or hashlib.sha256(file.read_bytes()).hexdigest()!=report["evidence_digest"]:
            raise ValueError("Incompatible evidence or encoder version")
        self.store=store;self.model=EvidenceNet()
        self.model.load_state_dict(load_file(str(file)),strict=True);self.model.eval()
        self.policy=report["results"]["learned_evidence"]
    def assess(self,owner,observations):
        regions=set(observations)
        if regions not in ({"ROI1"},{"ROI1","ROI2"}):
            raise ValueError("Expected ROI1, optionally ROI2")
        scores={};ids=None
        for z,vector in observations.items():
            result=self.store.search(owner,vector,z,top=4)
            if result["model_digest"]!=self.store.digest:raise ValueError("Memory version mismatch")
            candidates={c["identity"]:c["cosine_similarity"] for c in result["candidates"]}
            if len(candidates)!=3 or (ids is not None and set(ids)!=set(candidates)):
                return {"action":"request_manual_review","reason":"gallery_outside_validated_protocol","proposed_identity":None,"automatic_identity_write":False}
            ids=sorted(candidates)
            scores[z]=np.array([candidates[i] for i in ids],dtype=np.float32)
        threshold=self.policy["first_threshold" if len(scores)==1 else "second_threshold"]
        result=decide(self.model,ids,scores,threshold)
        result["encoder_digest"]=self.store.digest
        result["scope"]="controlled_roi_research"
        return result
