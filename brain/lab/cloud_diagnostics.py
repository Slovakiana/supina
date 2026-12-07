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


def fixture_bytes():
    import hashlib
    return b"P5\n256 256\n255\n"+hashlib.shake_256(b"supina-cloud-fixture-v1").digest(256*256)

def image_test(raw):
    if raw!=fixture_bytes():return {"status":"fixture_required"}
    if not _lock.acquire(blocking=False):return {"status":"busy"}
    try:
        from supina_brain.features import prepare,extract
        start=time.monotonic()
        img=cv2.imdecode(np.frombuffer(raw,np.uint8),cv2.IMREAD_GRAYSCALE)
        a=extract(prepare(img,frame=False)[0])
        b=extract(prepare(img.copy(),frame=False)[0])
        score=inliers(a,b)
        return {"status":"ok" if score>=8 else "failed","scope":"synthetic_image_only","features":len(a),"score":score,"elapsed_ms":round((time.monotonic()-start)*1000),"identification_enabled":False}
    finally:_lock.release()
