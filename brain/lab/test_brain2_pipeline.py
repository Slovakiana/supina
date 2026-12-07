"""Offline end-to-end staging demo: image -> regions -> durable memory -> evidence.
Synthetic textures only, not real fish validation. No user photos.
"""
import json,tempfile,time
from pathlib import Path
import numpy as np
from supina_brain.brain2 import Brain2,MemoryRecord
from supina_brain.multiregion import encode_regions
from supina_brain.persistent_memory import PersistentMemory
from supina_brain.model_registry import load_metric
from supina_brain.evidence_network import load_evidence
def main():
    root=Path("brain/lab/results")
    rng=np.random.default_rng(42)
    a=rng.integers(0,256,(180,400),dtype=np.uint8)
    b=rng.integers(0,256,(180,400),dtype=np.uint8)
    with tempfile.TemporaryDirectory() as d:
        path=Path(d)/"memory.db"
        m=PersistentMemory(path)
        for i,img in enumerate((a,b)):
            m.add("demo",MemoryRecord(str(i),str(i),"carp","left",encode_regions(img)),confirmed=True)
        brain=Brain2(metric=load_metric(root/"learned-weights.npz"),evidence=load_evidence(root/"brain2-evidence-weights.npz"))
        for r in PersistentMemory(path).load("demo","carp","left"):brain.remember(r,confirmed=True)
        t=time.perf_counter()
        q=encode_regions(np.clip(a.astype(float)*.85+20,0,255).astype(np.uint8))
        result=brain.think(q,"carp","left")
        assert result["candidates"][0]["identity"]=="0"
        assert result["candidates"][0]["evidence_network"]
        assert result["status"]=="manual_review"
        report={"status":"passed","elapsed_ms":(time.perf_counter()-t)*1000,"result":result,"note":"Synthetic textures, local staged memory, not field validation or live deployment."}
    (root/"brain2-end-to-end.json").write_text(json.dumps(report,indent=2));print(report)
if __name__=="__main__":main()
