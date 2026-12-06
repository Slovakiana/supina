"""Fail closed on identity leakage or missing image evidence."""
import json,collections
from pathlib import Path
ROOT=Path("brain/lab/results")
def audit(selection,field):
    split=collections.defaultdict(set);dates=collections.defaultdict(set);image_labels={}
    for row in selection["records"]:
        key=row["identity"],row["side"]
        split[row["identity"]].add(row["split"])
        dates[key].add(row["date"])
        prev=image_labels.setdefault(row["image_id"],key)
        if prev!=key: raise ValueError("Conflicting image identity")
    if any(len(x)!=1 for x in split.values()):raise ValueError("Identity leakage")
    if any(len(x)<2 for x in dates.values()):raise ValueError("Missing recapture")
    return {"selected_identities":len(split),"metadata_observations":len(selection["records"]),"identity_leakage":False,"field_review_downloads":field.get("downloaded",0),"verified_training_images":0,"training_ready":False,"reason":"No verified retained image dataset yet"}
if __name__=="__main__":
    report=audit(json.loads((ROOT/"melops-selection.json").read_text()),json.loads((ROOT/"field-import.json").read_text()))
    print(json.dumps(report,indent=2))
    (ROOT/"data-readiness.json").write_text(json.dumps(report,indent=2))
