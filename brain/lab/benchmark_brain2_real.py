"""Real fish crop benchmark for Brain2, including held-out identity queries.
Public Melops data; not carp, not full catch-photo validation.
"""
import json,time,tempfile,collections
from pathlib import Path
import numpy as np
from PIL import Image
from supina_brain.brain2 import Brain2,MemoryRecord
from supina_brain.multiregion import encode_regions
from supina_brain.persistent_memory import PersistentMemory
from supina_brain.model_registry import load_metric
from supina_brain.evidence_network import load_evidence
def main():
    root=Path("melops-crops")
    out=Path("brain/lab/results")
    rows=json.loads((root/"manifest.json").read_text())
    groups=collections.defaultdict(list); splits=collections.defaultdict(set)
    for r in rows:
        splits[r["identity"]].add(r["split"])
        groups[r["split"],r["side"],r["identity"]].append(r)
    if any(len(s)!=1 for s in splits.values()):raise ValueError("Identity leakage")
    groups={k:sorted(v,key=lambda r:r["date"]) for k,v in groups.items() if len({r["date"] for r in v})>=2}
    metric=load_metric(out/"learned-weights.npz"); evidence=load_evidence(out/"brain2-evidence-weights.npz")
    def encode(row):
        with Image.open(root/row["file"]) as im:
            return encode_regions(np.asarray(im.convert("L")))
    results={}
    with tempfile.TemporaryDirectory() as d:
        path=Path(d)/"memory.db"
        memory=PersistentMemory(path)
        for side in ("left","right"):
            ks=sorted(k for k in groups if k[:2]==("test",side))
            # Reserve entire identities for genuine open-set unknown evaluation.
            known=ks[:max(2,len(ks)*2//3)]; unknown=ks[len(known):]
            for k in known:
                row=groups[k][0];regions=encode(row)
                if regions:memory.add("research",MemoryRecord(k[2],row["file"],"melops",side,regions),confirmed=True)
            brain=Brain2(metric=metric,evidence=evidence)
            for record in PersistentMemory(path).load("research","melops",side):brain.remember(record,confirmed=True)
            for kind,keys in (("known",known),("unknown",unknown)):
                for k in keys:
                    for row in groups[k][1:]:
                        t=time.perf_counter();q=encode(row);d=brain.think(q,"melops",side)
                        candidates=d["candidates"];top=candidates[0] if candidates else None
                        results.setdefault(kind,[]).append({"correct":bool(top and top["identity"]==k[2]),"score":top["score"] if top else 0,"elapsed_ms":(time.perf_counter()-t)*1000,"status":d["status"]})
    report={"known_queries":len(results.get("known",[])),"unknown_queries":len(results.get("unknown",[])),"known_top1":float(np.mean([r["correct"] for r in results["known"]])),"unknown_score_max":max((r["score"] for r in results.get("unknown",[])),default=None),"rows":results,"note":"Exploratory real fish crop benchmark; unknown gallery exclusion by identity per side. No calibrated field threshold. No automatic acceptance."}
    (out/"brain2-real-crops.json").write_text(json.dumps(report,indent=2));print({k:v for k,v in report.items() if k!="rows"})
if __name__=="__main__":main()
