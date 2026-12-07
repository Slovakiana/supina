"""Bounded public research training callback. Never promotes a model."""
import hashlib,json,tempfile,os
from pathlib import Path
import numpy as np
from sklearn.neural_network import MLPClassifier
from sklearn.preprocessing import StandardScaler
from PIL import Image
from supina_brain.features import extract,prepare
from supina_brain.verify import inliers
from memory.training_worker import run_one
from memory.training_queue import enqueue
from memory.build_manifest import build
def main():
    root=Path("melops-crops")
    rows=json.loads((root/"manifest.json").read_text())
    # Public dataset: use original fixed identity splits; this is a research queue,
    # not admission into the private field-photo training service.
    valid=[]
    for r in rows:
        p=(root/r["file"]).resolve()
        if not p.is_relative_to(root.resolve()) or p.stat().st_size>8*1024*1024:raise ValueError("Invalid image")
        raw=p.read_bytes()
        h=hashlib.sha256(raw).hexdigest()
        if r.get("crop_sha256") and r["crop_sha256"]!=h:raise ValueError("Crop integrity mismatch")
        valid.append((r,h))
    seen={}
    for r,h in valid:
        if h in seen and seen[h]!=r["identity"]:raise ValueError("Conflicting labels")
        seen[h]=r["identity"]
    samples=[dict(r,sha256=h) for r,h in valid]
    digest=hashlib.sha256(json.dumps(samples,sort_keys=True,separators=(",",":")).encode()).hexdigest()
    from collections import defaultdict
    groups=defaultdict(list)
    for r in samples:groups[r["split"],r["identity"],r["side"]].append(r)
    ids={s:{k[1] for k in groups if k[0]==s} for s in ("train","validation","test")}
    if any(ids[a]&ids[b] for a,b in (("train","validation"),("train","test"),("validation","test"))):raise ValueError("Identity leakage")
    out=Path("brain/lab/results")
    def trainer(requested):
        if requested!=digest:raise ValueError("Digest mismatch")
        cache={}
        def enc(r):
            p=root/r["file"]
            if r["file"] not in cache:
                import io
                raw=p.read_bytes()
                if hashlib.sha256(raw).hexdigest()!=r["sha256"]:raise ValueError("Image changed")
                with Image.open(io.BytesIO(raw)) as im:
                    if im.width*im.height>24000000:raise ValueError("Image too large")
                    cache[r["file"]]=extract(prepare(np.asarray(im.convert("L")),frame=False)[0])
            return cache[r["file"]]
        def collect(split):
            result=[]
            for (s,fid,side),seq in sorted(groups.items()):
                if s!=split:continue
                seq=sorted(seq,key=lambda r:r["date"])
                other=[v[0] for (sp,g,b),v in sorted(groups.items()) if sp==s and g!=fid and b==side][:8]
                for q in seq[1:]:
                    if q["date"]==seq[0]["date"]:continue
                    a=enc(q)
                    for ref,label in [(seq[0],1)]+[(r,0) for r in other]:
                        b=enc(ref);n=min(len(a),len(b))
                        if n<8:continue
                        score=inliers(a,b)
                        result.append(([np.log1p(score),score/n,np.log1p(n)],label))
            return result
        data={s:collect(s) for s in ids}
        X,y=map(np.asarray,zip(*data["train"]))
        scaler=StandardScaler().fit(X)
        model=MLPClassifier(hidden_layer_sizes=(16,8),random_state=42,max_iter=300).fit(scaler.transform(X),y)
        from sklearn.metrics import roc_auc_score
        report={"manifest_sha256":digest,"model":"melops-evidence-mlp-research","images":len(samples),"identity_counts":{s:len(v) for s,v in ids.items()},"pair_counts":{s:len(v) for s,v in data.items()},"status":"candidate_saved","promotion":"manual_only","source":"https://doi.org/10.5281/zenodo.17404087"}
        for s in ("validation","test"):
            a,b=map(np.asarray,zip(*data[s]))
            report[s]={"auc":float(roc_auc_score(b,model.predict_proba(scaler.transform(a))[:,1])),"geometry_auc":float(roc_auc_score(b,a[:,0]))}
        np.savez(out/"worker-candidate.npz",mean=scaler.mean_,scale=scaler.scale_,**{f"weight_{i}":w for i,w in enumerate(model.coefs_)},**{f"bias_{i}":b for i,b in enumerate(model.intercepts_)})
        (out/"worker-candidate.json").write_text(json.dumps(report,indent=2))
        return report
    # Deliberately isolated research queue, no bypass of private admission policy.
    import sqlite3
    from datetime import datetime,timezone
    with tempfile.TemporaryDirectory() as d:
        db=Path(d)/"research.db"
        with sqlite3.connect(db) as conn:
            conn.execute("CREATE TABLE jobs (digest TEXT PRIMARY KEY, created_at TEXT NOT NULL, status TEXT NOT NULL, train_photos INTEGER NOT NULL)")
            conn.execute("INSERT INTO jobs VALUES(?,?,?,?)",(digest,datetime.now(timezone.utc).isoformat(),"queued",sum(r["split"]=="train" for r in samples)))
        result=run_one(db,trainer)
        print(result)
        if result["status"]!="completed":raise RuntimeError("Research training failed")
        print((out/"worker-candidate.json").read_text())
if __name__=="__main__":main()
