"""Validate human-reviewed proposal labels, never treat proposals as ground truth."""
import json,math
from pathlib import Path

def build(report,reviews):
    images={r["image_id"]:r for r in report["images"]}
    if len(images)!=len(report["images"]):raise ValueError("Duplicate images")
    seen=set();samples=[]
    for row in reviews:
        image=row["image_id"];idx=row["proposal_index"];label=row["label"]
        if image not in images or type(idx) is not int or not 0<=idx<len(images[image]["ellipses"]):raise ValueError("Unknown proposal")
        if label not in ("scale","not_scale","uncertain"):raise ValueError("Invalid label")
        key=(image,idx)
        if key in seen:raise ValueError("Duplicate review")
        seen.add(key)
        if label=="uncertain":continue
        ellipse=images[image]["ellipses"][idx]
        if len(ellipse)!=6 or not all(isinstance(v,(int,float)) and math.isfinite(v) for v in ellipse):raise ValueError("Invalid ellipse")
        samples.append({"image_id":image,"proposal_index":idx,"ellipse":ellipse,"label":label})
    positives=sum(r["label"]=="scale" for r in samples)
    return {"schema":1,"reviewed":len(seen),"usable":len(samples),"positive":positives,"negative":len(samples)-positives,"samples":samples,"scope":"proposal classification only; no scale recall ground truth","ready":False}
def template(report):
    return [{"image_id":r["image_id"],"proposal_index":i,"label":"uncertain"} for r in report["images"] for i in range(len(r["ellipses"]))]
if __name__=="__main__":
    import argparse
    p=argparse.ArgumentParser();p.add_argument("report");p.add_argument("output");p.add_argument("--reviews");a=p.parse_args()
    report=json.loads(Path(a.report).read_text())
    result=build(report,json.loads(Path(a.reviews).read_text())) if a.reviews else template(report)
    with Path(a.output).open("x") as f:json.dump(result,f,indent=2)
