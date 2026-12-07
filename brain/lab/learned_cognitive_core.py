"""Learned hypothesis ranking; operational actions remain explicit research policy."""
import math
import numpy as np
import torch
from torch import nn

class EvidenceNet(nn.Module):
    def __init__(self):
        super().__init__()
        self.net=nn.Sequential(nn.Linear(6,24),nn.SiLU(),nn.Linear(24,12),nn.SiLU(),nn.Linear(12,1))
    def forward(self,x):
        return self.net(x).squeeze(-1)

def features(scores):
    """One feature row per gallery identity; missing ROI encoded explicitly.
    scores: {ROI1 or ROI2: 1D cosine scores in same gallery order}.
    """
    if not scores or not set(scores)<={"ROI1","ROI2"}:raise ValueError("Invalid regions")
    arrays={k:np.asarray(v,dtype=np.float32) for k,v in scores.items()}
    n=len(next(iter(arrays.values())))
    if not 2<=n<=200 or any(v.shape!=(n,) or not np.isfinite(v).all() or np.max(np.abs(v))>1.00001 for v in arrays.values()):
        raise ValueError("Invalid scores")
    cols=[]
    for z in ("ROI1","ROI2"):
        if z not in arrays:cols.extend([np.zeros(n),np.zeros(n),np.zeros(n)]);continue
        v=arrays[z]
        # Score against nearest competing hypothesis, not a probability.
        competitors=np.array([np.max(np.delete(v,i)) for i in range(n)])
        cols.extend([v,v-competitors,np.ones(n)])
    return np.stack(cols,axis=1).astype(np.float32)

def decide(model,identities,scores,threshold):
    if not math.isfinite(threshold) or not 0<=threshold<=1.01:
        raise ValueError("Invalid threshold")
    if len(set(identities))!=len(identities):raise ValueError("Duplicate identity")
    x=features(scores)
    if len(x)!=len(identities):raise ValueError("Gallery mismatch")
    with torch.inference_mode():
        values=torch.sigmoid(model(torch.from_numpy(x))).numpy()
    if not np.isfinite(values).all():raise ValueError("Invalid learned scores")
    ix=int(np.argmax(values))
    accepted=float(values[ix])>=threshold
    action="propose_identity_for_review" if accepted else ("request_other_region" if len(scores)==1 else "request_manual_review")
    return dict(action=action,proposed_identity=identities[ix] if accepted else None,
                best_score=float(values[ix]),candidate_scores={f:float(v) for f,v in zip(identities,values)},
                unknown_hypothesis=True,automatic_identity_write=False,calibrated_probability=False)
