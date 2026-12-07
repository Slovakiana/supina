"""Experimental scale-boundary proposals, not a trained scale detector.
Designed for already cropped fish flanks; no identity or acceptance claim.
"""
import cv2
import numpy as np

def propose(gray,mask=None):
    if gray.ndim!=2 or gray.dtype!=np.uint8:raise ValueError("Expected uint8 grayscale")
    h,w=gray.shape
    if min(h,w)<32 or max(h,w)>1600:raise ValueError("Unsupported crop size")
    if mask is not None and mask.shape!=gray.shape:raise ValueError("Mask shape mismatch")
    smooth=cv2.GaussianBlur(gray,(5,5),0)
    edges=cv2.Canny(smooth,35,100)
    if mask is not None:
        valid=cv2.erode((mask>0).astype(np.uint8),np.ones((7,7),np.uint8))
        edges[valid==0]=0
    contours,_=cv2.findContours(edges,cv2.RETR_LIST,cv2.CHAIN_APPROX_NONE)
    proposals=[]
    for cnt in contours:
        if len(cnt)<12:continue
        area=abs(cv2.contourArea(cnt))
        if not 30<=area<=.015*h*w:continue
        (x,y),(a,b),angle=cv2.fitEllipse(cnt)
        if min(a,b)<5 or max(a,b)>min(h,w)*.4 or min(a,b)/max(a,b)<.35:continue
        ellipse_area=np.pi*a*b/4
        fill=area/max(1.,ellipse_area)
        if not .45<=fill<=1.2:continue
        if not (a/2<x<w-a/2 and b/2<y<h-b/2):continue
        proposals.append((float(x),float(y),float(a),float(b),float(angle),float(abs(fill-1))))
    # Remove near-duplicate centers, preferring well fitting contours.
    result=[]
    for x,y,a,b,angle,error in sorted(proposals,key=lambda p:p[-1]):
        if any((x-q[0])**2+(y-q[1])**2<(.35*min(a,b,q[2],q[3]))**2 for q in result):continue
        result.append((x,y,a,b,angle,error))
        if len(result)>=500:break
    return {"status":"unvalidated_scale_candidates","proposals":result,"edge_pixels":int(np.count_nonzero(edges))}
