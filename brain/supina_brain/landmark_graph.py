"""Experimental local landmark graph. Nodes are image features, not segmented scales."""
import cv2
import numpy as np
from scipy.spatial.distance import cdist

def graph_evidence(a,b,ratio=.8):
    empty=dict(matches=0,support=0,edges=0,score=0.,coverage=0.)
    if min(len(a),len(b))<8:return empty
    matcher=cv2.BFMatcher(cv2.NORM_L2)
    def matches(x,y):
        return {m.queryIdx:m.trainIdx for p in matcher.knnMatch(x,y,k=2) if len(p)==2 for m,n in [p] if m.distance<ratio*n.distance}
    ab=matches(a.des,b.des);ba=matches(b.des,a.des)
    pairs=[(i,j) for i,j in ab.items() if ba.get(j)==i]
    if len(pairs)<8:return dict(empty,matches=len(pairs))
    p=a.xy[[i for i,j in pairs]].astype(float);q=b.xy[[j for i,j in pairs]].astype(float)
    dp=cdist(p,p);dq=cdist(q,q)
    # Estimate global scale robustly from noncoincident pair distances.
    valid=np.triu((dp>12)&(dq>12),1)
    if not valid.any():return dict(empty,matches=len(pairs))
    scale=np.median(dq[valid]/dp[valid])
    if not .25<=scale<=4:return dict(empty,matches=len(pairs))
    # Local graph edges must preserve relative distance and direction.
    vp=p[None,:,:]-p[:,None,:];vq=q[None,:,:]-q[:,None,:]
    angle=np.arctan2(vq[:,:,1],vq[:,:,0])-np.arctan2(vp[:,:,1],vp[:,:,0])
    rot=np.angle(np.mean(np.exp(1j*angle[valid])))
    angular=np.abs(np.angle(np.exp(1j*(angle-rot))))
    compatible=(dp>12)&(dq>12)&(np.abs(np.log((dq+1e-6)/(scale*dp+1e-6)))<.22)&(angular<.25)
    # Iteratively remove nodes with little mutual support.
    keep=np.ones(len(p),dtype=bool)
    for _ in range(len(p)):
        new=keep & (compatible[:,keep].sum(axis=1)>=3)
        if np.array_equal(new,keep):break
        keep=new
    n=int(keep.sum());edges=int(compatible[np.ix_(keep,keep)].sum()//2)
    if n<4:return dict(empty,matches=len(pairs))
    extent=np.ptp(a.xy,axis=0);span=np.ptp(p[keep],axis=0)
    coverage=float(np.prod(np.minimum(1,span/np.maximum(extent,1))))
    return dict(matches=len(pairs),support=n,edges=edges,coverage=coverage,score=float(n*np.sqrt(edges/max(1,n*(n-1)/2))*np.sqrt(coverage)))
