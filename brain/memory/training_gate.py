"""Conservative training admission policy; does not launch jobs or promote models."""
from datetime import datetime,timezone,timedelta
def decide(manifest,previous,now=None):
    now=now or datetime.now(timezone.utc)
    counts=manifest.get("counts",{})
    digest=manifest.get("manifest_sha256")
    if not manifest.get("ready") or not digest:return False,"manifest_not_ready"
    if any(counts.get(s,{}).get("identities",0)<n for s,n in (("train",50),("validation",20),("test",50))):return False,"insufficient_identities"
    if previous.get("manifest_sha256")==digest:return False,"unchanged_manifest"
    if previous.get("status") in ("queued","running"):return False,"job_already_active"
    if previous.get("created_at"):
        last=datetime.fromisoformat(previous["created_at"].replace("Z","+00:00"))
        if now-last<timedelta(days=1):return False,"daily_limit"
    if counts["train"]["photos"]-previous.get("train_photos",0)<100:return False,"insufficient_new_samples"
    return True,"candidate_training_allowed"
