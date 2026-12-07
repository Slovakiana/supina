"""Synthetic robustness benchmark, not field-photo or identity validation."""
import json,time
from pathlib import Path
import cv2,numpy as np
from supina_brain.features import extract,prepare
from supina_brain.verify import inliers
def main():
    rng=np.random.default_rng(42);rows=[]
    for i in range(8):
        img=rng.integers(0,256,(240,480),dtype=np.uint8)
        img=cv2.GaussianBlur(img,(3,3),.6)
        ref=extract(prepare(img,frame=False)[0])
        rot=cv2.getRotationMatrix2D((240,120),12,0.94)
        transformed={"rotation":cv2.warpAffine(img,rot,(480,240)),"brightness":cv2.convertScaleAbs(img,alpha=.7,beta=35),"blur":cv2.GaussianBlur(img,(5,5),1.2),"occlusion":img.copy(),"unrelated_texture":rng.integers(0,256,img.shape,dtype=np.uint8)}
        transformed["occlusion"][:,150:250]=0
        for name,x in transformed.items():
            t=time.perf_counter();q=extract(prepare(x,frame=False)[0]);s=inliers(ref,q)
            rows.append({"condition":name,"score":s,"ms":(time.perf_counter()-t)*1000})
    result={name:{"median_score":float(np.median([r["score"] for r in rows if r["condition"]==name])),"median_ms":float(np.median([r["ms"] for r in rows if r["condition"]==name]))} for name in sorted({r["condition"] for r in rows})}
    report={"conditions":result,"cases":len(rows),"note":"Synthetic textures only; not estimates of fish identification accuracy."}
    Path("brain/lab/results/robustness-synthetic.json").write_text(json.dumps(report,indent=2));print(report)
if __name__=="__main__":main()
