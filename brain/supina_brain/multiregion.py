"""Geometry-only multi-region evidence for carp, including sparse-scale mirror carp.
Candidate experiment; no calibrated field threshold or automatic acceptance.
"""
import cv2
import numpy as np
from .features import prepare,extract
from .verify import inliers
REGIONS={"upper":(.08,.05,.92,.44),"middle":(.12,.25,.88,.78),"rear":(.62,.10,.98,.85)}
def encode_regions(image,mask=None):
    h,w=image.shape[:2]
    result={}
    for name,(x0,y0,x1,y1) in REGIONS.items():
        a,b,c,d=int(x0*w),int(y0*h),int(x1*w),int(y1*h)
        if c-a<32 or d-b<32:continue
        region=image[b:d,a:c]
        m=None if mask is None else mask[b:d,a:c]
        gray,m=prepare(region,m,frame=False)
        f=extract(gray,m)
        if len(f)>=8:result[name]=f
    return result
def compare_regions(a,b):
    scores={name:inliers(a[name],b[name]) for name in sorted(a.keys()&b.keys())}
    return {"regions":scores,"best_region_score":max(scores.values(),default=0),"usable_regions":len(scores),"status":"manual_review"}

def encode_full_local(image,mask=None):
    """Separate candidate representation; keep original region encoder unchanged."""
    result=encode_regions(image,mask)
    f=extract(*prepare(image,mask,frame=False))
    if len(f)>=8:result["full"]=f
    return result

def combined_evidence(a,b,alpha=0.5):
    """Research ranking only; no field acceptance threshold."""
    if not 0<=alpha<=2:raise ValueError("Invalid fusion weight")
    if "full" not in a or "full" not in b:return None
    full=inliers(a["full"],b["full"])
    local={n:inliers(a[n],b[n]) for n in REGIONS if n in a and n in b}
    return {"full":full,"local":local,"score":float(np.log1p(full)+alpha*np.log1p(max(local.values(),default=0))),"status":"manual_review"}
