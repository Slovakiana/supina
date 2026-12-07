"""Validated NumPy inference for the research evidence MLP; no pickle."""
import numpy as np
from pathlib import Path
def load_evidence(path):
    with np.load(path,allow_pickle=False) as z:
        mean=np.asarray(z["mean"],dtype=float);scale=np.asarray(z["scale"],dtype=float)
        weights=[np.asarray(z[f"weight_{i}"],dtype=float) for i in range(3)]
        biases=[np.asarray(z[f"bias_{i}"],dtype=float) for i in range(3)]
    if mean.shape!=(4,) or scale.shape!=(4,) or np.any(scale<=0):raise ValueError("Invalid scaler")
    for w,b,shape in zip(weights,biases,[(4,16),(16,8),(8,1)]):
        if w.shape!=shape or b.shape!=(shape[1],):raise ValueError("Invalid network shape")
    if not all(np.isfinite(a).all() for a in [mean,scale,*weights,*biases]):raise ValueError("Nonfinite weights")
    return mean,scale,weights,biases
def evidence_score(score,npoints,metric_score,model):
    if score<0 or npoints<8 or score>npoints or not 0<=metric_score<=1:raise ValueError("Invalid evidence")
    mean,scale,weights,biases=model
    x=(np.array([np.log1p(score),score/npoints,metric_score,np.log1p(npoints)])-mean)/scale
    for i,(w,b) in enumerate(zip(weights,biases)):
        x=x@w+b
        if i<2:x=np.maximum(x,0.)
    return float(1/(1+np.exp(-np.clip(x[0],-60,60))))
