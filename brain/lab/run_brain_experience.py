"""Functional walkthrough of the same operator runtime, using licensed controlled ROI crops."""
import json,sys,tempfile
from pathlib import Path
import cv2
from brain_runtime import Brain
from train_vision import load

def main(folder):
    report=json.loads((Path(folder)/"report.json").read_text())
    ids=report["split_ids"]["test"];data=load()
    def photo(z,s,f):
        ok,raw=cv2.imencode(".png",data[z,s,f])
        if not ok:raise RuntimeError("Image encoding failed")
        return raw.tobytes()
    with tempfile.TemporaryDirectory() as tmp:
        path=Path(tmp)/"brain.sqlite"
        brain=Brain(folder,path)
        for i,f in enumerate(ids[:3]):
            event=f"reference-{i}"
            for z in ("ROI1","ROI2"):brain.observe(event,"left",z,photo(z,"01",f))
            brain.confirm(event,f,"Zenodo 7654255 verified dataset identity")
        assert brain.status()["identities"]==3
        del brain
        brain=Brain(folder,path)
        outcomes=[]
        for i,f in enumerate(ids):
            event=f"query-{i}"
            first=brain.observe(event,"left","ROI1",photo("ROI1","02",f))
            assert first["action"]=="request_other_region"
            second=brain.observe(event,"left","ROI2",photo("ROI2","02",f))
            assert not second["automatic_identity_write"]
            outcomes.append({"known":i<3,"correct":second["proposed_identity"]==f,"action":second["action"]})
        assert brain.status()["confirmed_observations"]==6
        brain.confirm("query-3",ids[3],"Zenodo 7654255 verified dataset identity")
        assert brain.status()["identities"]==4
        del brain
        brain=Brain(folder,path)
        assert brain.status()["identities"]==4
        result={"status":brain.status(),"outcomes":outcomes,"events":brain.events(200),"note":"Functional research workflow, same controlled ROI cohort; left is a fixture partition, not verified anatomical side; not independent validation."}
        Path("runtime-experience.json").write_text(json.dumps(result,indent=2))
        for e in result["events"]:print(e["time"],e["kind"],json.dumps(e["detail"]),flush=True)
if __name__=="__main__":main(sys.argv[1])
