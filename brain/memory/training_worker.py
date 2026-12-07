"""One-job worker. A trusted trainer callback must revalidate consent and image hashes.
No schedule, shell execution, model promotion or external data transfer.
"""
from memory.training_queue import claim,finish
def run_one(db_path,trainer):
    digest=claim(db_path)
    if digest is None:return {"status":"idle"}
    try:
        # Callback returns only when a validated candidate artifact is safely written.
        result=trainer(digest)
        if not isinstance(result,dict) or result.get("manifest_sha256")!=digest or result.get("status")!="candidate_saved":
            raise ValueError("Trainer did not return candidate evidence")
    except Exception:
        finish(db_path,digest,False)
        return {"status":"failed","manifest_sha256":digest}
    finish(db_path,digest,True)
    return {"status":"completed","manifest_sha256":digest,"promotion":"manual_only"}
