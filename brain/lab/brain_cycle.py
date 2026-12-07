"""Local operator-authorized learning loop. Does not publish or activate models."""
import argparse,hashlib,json,time
from pathlib import Path
from brain_runtime import Brain
from brain_learn import learn

class Cycle:
    def __init__(self,brain,weights,inbox,candidates,trainer=learn):
        self.brain=brain;self.weights=Path(weights);self.inbox=Path(inbox).resolve();self.candidates=Path(candidates).resolve()
        self.trainer=trainer
        self.inbox.mkdir(parents=True,exist_ok=True);self.candidates.mkdir(parents=True,exist_ok=True)
        with brain.connect() as db:
            db.execute("CREATE TABLE IF NOT EXISTS learning_jobs (model TEXT, manifest TEXT, state TEXT NOT NULL, detail TEXT, PRIMARY KEY(model,manifest))")
    def tick(self):
        for folder in sorted(self.inbox.iterdir())[:100]:
            if not folder.is_dir() or not folder.resolve().is_relative_to(self.inbox):continue
            manifest=folder/"manifest.json";audit=folder/"audit.json";images=folder/"images"
            if not all(p.resolve().is_relative_to(folder.resolve()) for p in (manifest,audit,images)):continue
            if not manifest.is_file() or not audit.is_file() or not images.is_dir():continue
            if manifest.stat().st_size>2_000_000 or audit.stat().st_size>16_384:continue
            try:
                meta=json.loads(audit.read_text())
                sha=hashlib.sha256(manifest.read_bytes()).hexdigest()
                ref=meta.get("review_reference")
                if meta.get("approved") is not True or meta.get("manifest_sha256")!=sha or not isinstance(ref,str) or not ref.strip() or len(ref)>512:continue
            except (OSError,ValueError,TypeError,AttributeError):continue
            with self.brain.connect() as db:
                db.execute("BEGIN IMMEDIATE")
                claimed=db.execute("INSERT OR IGNORE INTO learning_jobs VALUES(?,?,?,?)",(self.brain.digest,sha,"running",None)).rowcount
                if claimed:self.brain.log("LEARNING_START",{"manifest":sha,"scope":"candidate_only"},db)
            if not claimed:continue
            try:
                result=self.trainer(self.weights,manifest,images,self.candidates/sha,ref,on_epoch=lambda row:self.brain.log("LEARNING_EPOCH",{"manifest":sha,**row}))
                if result.get("manifest_sha256")!=sha or result.get("parent_digest")!=self.brain.digest or result.get("automatic_activation") is not False:
                    raise ValueError("Trainer contract mismatch")
                state=result["status"]
                if state not in ("retained_parent","candidate_saved_for_manual_review"):raise ValueError("Unexpected trainer outcome")
                detail={"manifest":sha,"decision":state,"automatic_activation":False}
            except Exception as exc:
                state="failed";detail={"manifest":sha,"decision":state,"error_type":type(exc).__name__}
            with self.brain.connect() as db:
                db.execute("UPDATE learning_jobs SET state=?,detail=? WHERE model=? AND manifest=?",(state,json.dumps(detail),self.brain.digest,sha))
                self.brain.log("LEARNING_END",detail,db)
            return detail
        return {"decision":"idle_or_no_new_audited_bundle"}
def main():
    p=argparse.ArgumentParser(description="Šupina autonomous local learning cycle")
    p.add_argument("--weights",required=True);p.add_argument("--db",default="brain-state/brain.sqlite");p.add_argument("--inbox",default="brain-state/inbox");p.add_argument("--candidates",default="brain-state/candidates");p.add_argument("--watch",action="store_true")
    a=p.parse_args()
    cycle=Cycle(Brain(a.weights,a.db),a.weights,a.inbox,a.candidates)
    while True:
        result=cycle.tick();print(json.dumps(result),flush=True)
        if not a.watch:break
        time.sleep(30)
if __name__=="__main__":main()
