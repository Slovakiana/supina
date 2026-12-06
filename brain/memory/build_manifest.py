"""Build reproducible training manifests from confirmed, consented observations.
No network access, no image export, no automatic model activation.
Input JSON must be exported by a trusted, authorized backend.
"""
import hashlib
import json
import re
import sys
from pathlib import Path
from collections import defaultdict

def build(rows):
    eligible={}
    conflicts=set()
    rejected=defaultdict(int)
    for row in rows:
        if row.get("status")!="confirmed" or row.get("training_consent") is not True:
            rejected["unconfirmed_or_no_consent"]+=1
            continue
        required=("owner_id","identity_id","id","sha256","storage_key","species","anatomical_side")
        if any(not isinstance(row.get(k),str) or not row[k].strip() for k in required):
            rejected["missing_metadata"]+=1
            continue
        if not re.fullmatch(r"[a-f0-9]{64}",row["sha256"]) or row["anatomical_side"] not in ("left","right"):
            rejected["invalid_hash_or_side"]+=1
            continue
        key=row["sha256"]
        identity=(row["owner_id"],row["identity_id"])
        old=eligible.get(key)
        if old is not None:
            if identity!=(old["owner_id"],old["identity_id"]):
                conflicts.add(key)
            rejected["duplicate"]+=1
            continue
        eligible[key]={k:row[k] for k in required}
    for key in conflicts:
        eligible.pop(key,None)
        rejected["conflicting_identity"]+=1
    groups=defaultdict(list)
    for row in eligible.values():
        groups[(row["owner_id"],row["identity_id"],row["species"],row["anatomical_side"])].append(row)
    samples=[]
    for group in groups.values():
        if len(group)<2:
            rejected["no_positive_pair"]+=len(group)
            continue
        for row in group:
            # Keep all sides/species of one owner-scoped identity in the same split.
            identity=json.dumps([row["owner_id"],row["identity_id"]],separators=(",",":"))
            bucket=int(hashlib.sha256(("supina-split-v1:"+identity).encode()).hexdigest()[:8],16)%100
            row["split"]="train" if bucket<60 else "validation" if bucket<80 else "test"
            samples.append(row)
    samples.sort(key=lambda r:(r["split"],r["owner_id"],r["identity_id"],r["id"]))
    canonical=json.dumps(samples,sort_keys=True,separators=(",",":"))
    counts={s:{"photos":sum(r["split"]==s for r in samples),"identities":len({(r["owner_id"],r["identity_id"]) for r in samples if r["split"]==s})} for s in ("train","validation","test")}
    return {"schema":1,"manifest_sha256":hashlib.sha256(canonical.encode()).hexdigest(),"counts":counts,"excluded":dict(rejected),"ready":all(v["identities"]>=2 for v in counts.values()),"samples":samples}

if __name__=="__main__":
    if len(sys.argv)!=3: raise SystemExit("usage: build_manifest.py private-input.json private-output.json")
    rows=json.loads(Path(sys.argv[1]).read_text(encoding="utf-8"))
    report=build(rows)
    dest=Path(sys.argv[2])
    # Private manifest contains owner IDs and storage paths. Never publish to Git.
    import os
    fd=os.open(dest,os.O_WRONLY|os.O_CREAT|os.O_EXCL,0o600)
    with os.fdopen(fd,"w",encoding="utf-8") as f: json.dump(report,f,indent=2)
    print(json.dumps({k:v for k,v in report.items() if k!="samples"},indent=2))
