"""Run the public carp benchmark outside the web session."""
import sys
import json
import datetime
import traceback
import zipfile
import os
from pathlib import Path
sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
import cv2
import numpy as np
from research import archives,download_disk,evaluate
from supina_brain.verify import inliers

class Progress:
    def progress(self,value):
        print(f"Benchmark {value:.0%}",flush=True)

def fingerprint(gray,feat):
    canvas=cv2.cvtColor((gray*.55).astype(np.uint8),cv2.COLOR_GRAY2BGR)
    for x,y in feat.xy:
        cv2.circle(canvas,(round(float(x)),round(float(y))),2,(180,245,65),1,cv2.LINE_AA)
    return canvas

def main():
    out=Path("brain/lab/results")
    out.mkdir(parents=True,exist_ok=True)
    license,files=archives(7654255)
    print("License:",license,"Archives:",[(f[0],f[1]) for f in files],flush=True)
    if license.get("id")!="cc-by-4.0":
        raise RuntimeError("Unexpected dataset license")
    name,size,url=next(f for f in files if f[0]=="Processed.zip")
    print("Downloading",name,size,flush=True)
    with download_disk(url,size) as raw:
        print("Downloaded",flush=True)
        with zipfile.ZipFile(raw) as z:
            print("Archive entries:",len(z.infolist()),flush=True)
            print("Sample paths:",[i.filename for i in z.infolist() if not i.is_dir()][:40],flush=True)
        raw.seek(0)
        import pandas as pd
        zones=[]
        frames=[]
        memory={}
        def save_memory(roi,samples):
            for (session,fid),(gray,feat) in samples.items():
                key=f"{roi}/{session}/{fid}"
                memory[key+"/xy"]=feat.xy
                memory[key+"/des"]=feat.des
        for zone in ("ROI1","ROI2"):
            print("Evaluating",zone,flush=True)
            raw.seek(0)
            frame,ex,photos,identities=evaluate(raw,zone,10000,Progress(),save_memory)
            frame["roi"]=zone
            frames.append(frame)
            grow=frame[frame.method=="Rastúca galéria"]
            cal=grow[grow.session=="02"]
            test=grow[grow.session>"02"]
            if cal.empty or test.empty: raise ValueError("Missing calibration or test sessions")
            def metrics(data,threshold):
                return float(((data.correct==1)&(data.score>=threshold)).mean()),float((data.unknown_score>=threshold).mean())
            threshold=max(range(1,int(max(cal.score.max(),cal.unknown_score.max()))+2),key=lambda t:(metrics(cal,t)[0]-metrics(cal,t)[1],t))
            tar,far=metrics(test,threshold)
            zones.append(dict(roi=zone,identities=identities,photos=photos,closed_accuracy_pct=round(100*grow.correct.mean(),2),threshold=threshold,test_queries=len(test),known_correct_accepted_pct=round(100*tar,2),unknown_false_accept_pct=round(100*far,2)))
            print(zones[-1],flush=True)
            if zone=="ROI1":
                example,total,ids=ex,photos,identities
        df=pd.concat(frames,ignore_index=True)
        np.savez_compressed(out/"research-memory.npz",**memory)
        # Compact measured reference similarity graph, no invented embedding positions.
        from supina_brain.features import Features
        similarities=[]
        for zone in ("ROI1","ROI2"):
            keys=sorted(k[:-3] for k in memory if k.startswith(zone+"/01/") and k.endswith("/xy"))
            for i,a in enumerate(keys):
                fa=Features(memory[a+"/xy"],memory[a+"/des"])
                for b in keys[i+1:]:
                    fb=Features(memory[b+"/xy"],memory[b+"/des"])
                    similarities.append(dict(roi=zone,a=a.split("/")[-1],b=b.split("/")[-1],score=max(inliers(fa,fb),inliers(fb,fa))))
        print("Measured reference pairs:",len(similarities),flush=True)
    report=dict(schema=1,created=datetime.datetime.now(datetime.timezone.utc).isoformat(),source="https://zenodo.org/records/7654255",license="CC BY 4.0",archive=name,roi="ROI1",photos=total,identities=ids,rows=df.to_dict(orient="records"),run_id=os.environ.get("GITHUB_RUN_ID","local"))
    report.update(schema=3,similarities=similarities,zones=zones,memory_samples=len(memory)//2,photos=sum(z["photos"] for z in zones),roi="ROI1 + ROI2")
    if example:
        g,q,h,t,fid,pred=example
        a,b=fingerprint(g,q),fingerprint(h,t)
        canvas=np.zeros((max(a.shape[0],b.shape[0]),a.shape[1]+b.shape[1],3),np.uint8)
        canvas[:a.shape[0],:a.shape[1]]=a
        canvas[:b.shape[0],a.shape[1]:]=b
        cv2.setRNGSeed(42)
        pairs=cv2.FlannBasedMatcher(dict(algorithm=1,trees=4),dict(checks=48)).knnMatch(q.des,t.des,k=2)
        good=[p[0] for p in pairs if len(p)==2 and p[0].distance<.8*p[1].distance]
        count=0
        if len(good)>=8:
            src=q.xy[[m.queryIdx for m in good]]
            dst=t.xy[[m.trainIdx for m in good]]
            _,mask=cv2.estimateAffinePartial2D(src,dst,method=cv2.RANSAC,ransacReprojThreshold=6.,maxIters=4000,confidence=.999,refineIters=10)
            if mask is not None:
                for i in np.flatnonzero(mask.ravel()):
                    cv2.line(canvas,tuple(np.rint(src[i]).astype(int)),tuple(np.rint(dst[i]+[a.shape[1],0]).astype(int)),(180,240,65),1,cv2.LINE_AA)
                    count+=1
        # Encode small preview in JSON for atomic publication as a single file.
        import base64
        ok,buf=cv2.imencode(".jpg",canvas,[cv2.IMWRITE_JPEG_QUALITY,82])
        if ok: report["example"]=dict(image=base64.b64encode(buf).decode("ascii"),actual=fid,predicted=pred,verified=count)
    (out/"latest.json").write_text(json.dumps(report,ensure_ascii=False),encoding="utf-8")
    print(df.groupby(["session","method"]).correct.mean().to_string(),flush=True)
    print("Completed",flush=True)

if __name__=="__main__":
    cv2.setNumThreads(1)
    main()
