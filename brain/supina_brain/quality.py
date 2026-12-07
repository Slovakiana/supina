"""Image quality indicators, not calibrated acceptance thresholds."""
import cv2,numpy as np
from .features import prepare,extract
def assess(image,mask=None):
    if image.ndim==3: gray=cv2.cvtColor(image,cv2.COLOR_BGR2GRAY)
    else:gray=image
    if gray.ndim!=2 or min(gray.shape)<32:raise ValueError("Image too small")
    if gray.dtype!=np.uint8:raise ValueError("Expected uint8 pixels")
    h,w=gray.shape
    if mask is not None and mask.shape!=gray.shape:raise ValueError("Invalid mask")
    ratio=min(1.,800/max(h,w))
    g=cv2.resize(gray,(max(1,round(w*ratio)),max(1,round(h*ratio))),interpolation=cv2.INTER_AREA)
    m=None if mask is None else cv2.resize((mask>0).astype(np.uint8),(g.shape[1],g.shape[0]),interpolation=cv2.INTER_NEAREST)
    valid=np.ones(g.shape,bool) if m is None else m.astype(bool)
    if not valid.any():raise ValueError("Empty fish mask")
    v=g[valid]
    lap=cv2.Laplacian(g,cv2.CV_32F)
    inner=valid if m is None else cv2.erode(m,np.ones((5,5),np.uint8)).astype(bool)
    focus=float(lap[inner].var()) if inner.any() else 0.
    p,pm=prepare(gray,mask,frame=False); f=extract(p,pm)
    return {"width":w,"height":h,"focus_indicator":focus,"dark_fraction":float(np.mean(v<=5)),"bright_fraction":float(np.mean(v>=250)),"contrast":float(v.std()),"feature_count":len(f),"status":"insufficient_features" if len(f)<8 else "unvalidated_quality_indicators"}
