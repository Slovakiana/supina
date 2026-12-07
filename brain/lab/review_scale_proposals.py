"""Export real scale proposal overlays for manual annotation review, no ground-truth claims."""
import json
from pathlib import Path
import cv2
import numpy as np
from supina_brain.scale_proposals import propose
def main():
    root=Path("melops-crops")
    out=Path("scale-review");out.mkdir(exist_ok=True)
    rows=json.loads((root/"manifest.json").read_text())
    selected=[];seen=set()
    for r in sorted(rows,key=lambda x:(x["identity"],x["date"])):
        if r["split"]!="validation" or r["identity"] in seen:continue
        selected.append(r);seen.add(r["identity"])
        if len(selected)==12:break
    report=[]
    for i,r in enumerate(selected):
        img=cv2.imread(str(root/r["file"]))
        if img is None:raise ValueError("Unreadable image")
        result=propose(cv2.cvtColor(img,cv2.COLOR_BGR2GRAY))
        overlay=img.copy()
        for idx,(x,y,a,b,angle,error) in enumerate(result["proposals"]):
            cv2.ellipse(overlay,((x,y),(a,b),angle),(50,210,90),1,cv2.LINE_AA)
            cv2.putText(overlay,str(idx),(int(x),int(y)),cv2.FONT_HERSHEY_SIMPLEX,.35,(255,255,255),2,cv2.LINE_AA)
            cv2.putText(overlay,str(idx),(int(x),int(y)),cv2.FONT_HERSHEY_SIMPLEX,.35,(0,0,0),1,cv2.LINE_AA)
        name=f"review-{i+1:02d}"
        cv2.imwrite(str(out/(name+"-original.png")),img)
        cv2.imwrite(str(out/(name+"-proposals.png")),overlay)
        report.append({"image_id":r["image_id"],"identity":r["identity"],"file":name,"candidates":len(result["proposals"]),"ellipses":result["proposals"],"verified_scales":None})
    (out/"report.json").write_text(json.dumps({"source":"https://doi.org/10.5281/zenodo.17404087","status":"manual_annotation_required","images":report},indent=2))
    from memory.scale_annotations import template
    (out/"reviews-template.json").write_text(json.dumps(template({"images":report}),indent=2))
    print({"images":len(report),"proposals":sum(r["candidates"] for r in report),"verified_scales":None})
if __name__=="__main__":main()
