"""Admission for local consented carp training data, not a consent verification service."""
import hashlib
import json
from pathlib import Path
from PIL import Image

def admit(path,root):
    root=Path(root).resolve()
    rows=json.loads(Path(path).read_text())
    if not isinstance(rows,list) or not 1<=len(rows)<=10000:raise ValueError("Invalid manifest size")
    seen=set(); observations=set(); splits={}; events={}
    for row in rows:
        if row.get("species")!="Cyprinus carpio" or row.get("identity_verified") is not True or row.get("training_allowed") is not True:
            raise ValueError("Carp identity and training permission required")
        if not all(isinstance(row.get(k),str) and row[k].strip() for k in ("identity","capture_event","observation","verification_reference","permission_reference","file","sha256")):
            raise ValueError("Missing provenance")
        identity=row["identity"]; split=row.get("split"); side=row.get("side")
        if split not in ("train","validation","test") or side not in ("left","right"):raise ValueError("Invalid split or side")
        if identity in splits and splits[identity]!=split:raise ValueError("Identity leakage")
        splits[identity]=split
        if row["observation"] in observations:raise ValueError("Duplicate observation")
        observations.add(row["observation"])
        file=(root/row["file"]).resolve()
        if not file.is_relative_to(root) or not file.is_file() or file.stat().st_size>15*1024*1024:raise ValueError("Invalid image path or size")
        digest=hashlib.sha256(file.read_bytes()).hexdigest()
        if digest!=row["sha256"] or digest in seen:raise ValueError("Duplicate image or digest mismatch")
        seen.add(digest)
        with Image.open(file) as im:
            if im.format not in ("JPEG","PNG","WEBP") or im.width*im.height>25000000:raise ValueError("Invalid image format or dimensions")
            im.verify()
        events.setdefault((identity,side),set()).add(row["capture_event"])
    eligible={key for key,ev in events.items() if len(ev)>=2}
    if not eligible:raise ValueError("No verified repeated captures on the same side")
    return {"photos":len(rows),"identities":len(splits),"split_identities":{s:sum(v==s for v in splits.values()) for s in ("train","validation","test")},"eligible_identity_sides":len(eligible),"status":"manifest_validated","note":"Declared identity and permission evidence still requires human audit. No training or production writes."}
