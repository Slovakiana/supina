"""Safe, offline research model inspection and inference.
A candidate is never automatically activated in the serving API.
"""
from pathlib import Path
import json
import numpy as np

def load_metric(path):
    with np.load(path,allow_pickle=False) as z:
        mean=np.asarray(z["mean"],dtype=np.float64)
        scale=np.asarray(z["scale"],dtype=np.float64)
        weights=[np.asarray(z["weight_"+str(i)],dtype=np.float64) for i in range(3)]
        biases=[np.asarray(z["bias_"+str(i)],dtype=np.float64) for i in range(3)]
    if mean.shape!=(256,) or scale.shape!=(256,) or np.any(scale<=0):
        raise ValueError("Invalid scaler")
    for w,b,shape in zip(weights,biases,[(256,64),(64,32),(32,1)]):
        if w.shape!=shape or b.shape!=(shape[1],):
            raise ValueError("Invalid model architecture")
    if not all(np.isfinite(a).all() for a in [mean,scale,*weights,*biases]):
        raise ValueError("Nonfinite model")
    return mean,scale,weights,biases

def summary(des):
    des=np.asarray(des,dtype=np.float64)
    if des.ndim!=2 or des.shape[1]!=128 or not len(des) or not np.isfinite(des).all():
        raise ValueError("Invalid descriptors")
    return np.concatenate([des.mean(0),des.std(0)])

def pair_score(a,b,model):
    mean,scale,weights,biases=model
    x=(np.abs(summary(a)-summary(b))-mean)/scale
    for i,(w,bias) in enumerate(zip(weights,biases)):
        x=x@w+bias
        if i<2: x=np.maximum(x,0.)
    return float(1/(1+np.exp(-np.clip(x[0],-60,60))))

def inspect_reports(root):
    root=Path(root)
    models=[]
    for name,file in [("rootsift-geometry","latest.json"),("rootsift-pair-mlp","learning.json"),("vision-cnn","vision.json")]:
        p=root/file
        if not p.exists():
            models.append({"model":name,"status":"report_missing"})
            continue
        try:
            d=json.loads(p.read_text(encoding="utf-8"))
            models.append({"model":name,"status":"research_report","run_id":d.get("run_id"),"test_top1":d.get("test_top1"),"eligible_for_automatic_activation":False})
        except (ValueError,OSError):
            models.append({"model":name,"status":"invalid_report"})
    return models
