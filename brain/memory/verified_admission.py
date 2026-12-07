"""Verify actual image bytes for trusted private manifests before queue admission."""
import hashlib,json,re
from pathlib import Path
from memory.training_queue import enqueue
def verified_enqueue(db_path,manifest,root):
    root=Path(root).resolve()
    samples=manifest.get("samples",[])
    canonical=json.dumps(samples,sort_keys=True,separators=(",",":"))
    if hashlib.sha256(canonical.encode()).hexdigest()!=manifest.get("manifest_sha256"):
        return False,"manifest_digest_mismatch"
    inventory=set()
    if not samples or len(samples)>10000:return False,"invalid_sample_count"
    total=0
    for row in samples:
        h=row.get("sha256","");key=row.get("storage_key")
        if not re.fullmatch(r"[a-f0-9]{64}",h) or not isinstance(key,str):return False,"invalid_sample"
        p=(root/key).resolve()
        if not p.is_relative_to(root) or not p.is_file():return False,"missing_or_unsafe_image"
        size=p.stat().st_size
        total+=size
        if size>8*1024*1024 or total>2*1024**3:return False,"byte_budget"
        raw=p.read_bytes()
        if hashlib.sha256(raw).hexdigest()!=h:return False,"image_hash_mismatch"
        inventory.add(h)
    return enqueue(db_path,manifest,inventory)
