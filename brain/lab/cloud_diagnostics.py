"""Public cloud diagnostic: bounded synthetic CPU inference only, no user photos."""
import threading,time
import numpy as np
import cv2
from supina_brain.features import Features
from supina_brain.verify import inliers
_lock=threading.Lock()

def self_test():
    if not _lock.acquire(blocking=False):return {"status":"busy"}
    try:
        start=time.monotonic()
        rng=np.random.default_rng(42)
        xy=rng.uniform(0,500,(48,2)).astype(np.float32)
        des=rng.random((48,128),dtype=np.float32)
        des/=np.linalg.norm(des,axis=1,keepdims=True)
        a=Features(xy,des)
        b=Features(xy*1.1+20,des.copy())
        other=rng.random((48,128),dtype=np.float32)
        other/=np.linalg.norm(other,axis=1,keepdims=True)
        same=inliers(a,b);different=inliers(a,Features(xy,other))
        return {"status":"ok" if same>=40 and different<8 else "failed","scope":"synthetic_geometry_only","same_score":same,"unrelated_score":different,"elapsed_ms":round((time.monotonic()-start)*1000),"identification_enabled":False}
    finally:_lock.release()
