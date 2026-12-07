"""Train an experimental scale proposal classifier from reviewed labels only.
No detector recall claim; identity-disjoint evaluation; no automatic activation.
"""
import json,hashlib
from pathlib import Path
import cv2
import numpy as np
from memory.scale_annotations import build
def patch_features(img,ellipse):
    x,y,a,b,angle,_=ellipse
    if not (a>0 and b>0 and 0<=x<img.shape[1] and 0<=y<img.shape[0]):raise ValueError("Invalid proposal geometry")
    radius=int(np.ceil(max(a,b)*.75))
    if not 4<=radius<=512:raise ValueError("Unsupported patch size")
    patch=cv2.getRectSubPix(img,(2*radius+1,2*radius+1),(float(x),float(y)))
    patch=cv2.resize(patch,(32,32),interpolation=cv2.INTER_AREA)
    return patch.astype(np.float32).reshape(-1)/255.
def train(report,reviews,root,out):
    labels=build(report,reviews)["samples"]
    meta={r["image_id"]:r for r in report["images"]}
    data={s:[] for s in ("train","validation","test")}
    for row in labels:
        m=meta[row["image_id"]]
        identity=m.get("identity")
        if not isinstance(identity,str) or not identity:raise ValueError("Identity metadata required")
        bucket=int(hashlib.sha256(("scale-review-v1:"+identity).encode()).hexdigest()[:8],16)%100
        split="train" if bucket<60 else "validation" if bucket<80 else "test"
        p=(root/(m["file"]+"-original.png")).resolve()
        if not p.is_relative_to(root.resolve()) or p.stat().st_size>8*1024*1024:raise ValueError("Unsafe image")
        img=cv2.imread(str(p),cv2.IMREAD_GRAYSCALE)
        if img is None:raise ValueError("Unreadable image")
        data[split].append((identity,patch_features(img,row["ellipse"]),int(row["label"]=="scale")))
    counts={s:{"identities":len({i for i,_,_ in v}),"positive":sum(y for _,_,y in v),"negative":sum(1-y for _,_,y in v)} for s,v in data.items()}
    if any(v["identities"]<5 or min(v["positive"],v["negative"])<20 for v in counts.values()):
        return {"status":"insufficient_reviewed_data","counts":counts,"automatic_activation":False}
    from sklearn.neural_network import MLPClassifier
    from sklearn.metrics import roc_auc_score,balanced_accuracy_score
    def arrays(s):return np.array([x for _,x,_ in data[s]]),np.array([y for _,_,y in data[s]])
    X,y=arrays("train")
    model=MLPClassifier(hidden_layer_sizes=(32,8),random_state=42,max_iter=300,alpha=.1).fit(X,y)
    result={"status":"research_candidate","counts":counts,"automatic_activation":False,"scope":"classification of proposed contours only"}
    for s in ("validation","test"):
        X,y=arrays(s);p=model.predict_proba(X)[:,1]
        result[s]={"auc":float(roc_auc_score(y,p)),"balanced_accuracy":float(balanced_accuracy_score(y,p>=.5))}
    out.mkdir(parents=True,exist_ok=True)
    np.savez(out/"scale-classifier.npz",**{f"weight_{i}":w for i,w in enumerate(model.coefs_)},**{f"bias_{i}":b for i,b in enumerate(model.intercepts_)})
    return result
if __name__=="__main__":
    import argparse
    p=argparse.ArgumentParser();p.add_argument("root");p.add_argument("reviews");p.add_argument("output");a=p.parse_args()
    root=Path(a.root);out=Path(a.output)
    result=train(json.loads((root/"report.json").read_text()),json.loads(Path(a.reviews).read_text()),root,out)
    print(json.dumps(result,indent=2))
