"""Blind candidate discovery on licensed fish crops.
Identity labels are consulted only after ranking. No auto-enrollment.
"""
import json,collections,itertools
from pathlib import Path
import cv2,numpy as np
from PIL import Image,ImageOps,ImageDraw
from supina_brain.features import prepare,extract
def compare(a,b):
    if min(len(a),len(b))<8:return 0,[],[]
    matcher=cv2.BFMatcher(cv2.NORM_L2)
    pairs=matcher.knnMatch(a.des,b.des,k=2)
    reverse=matcher.knnMatch(b.des,a.des,k=2)
    back={m.queryIdx:m.trainIdx for p in reverse if len(p)==2 for m,n in [p] if m.distance<.8*n.distance}
    good=[m for p in pairs if len(p)==2 for m,n in [p] if m.distance<.8*n.distance and back.get(m.trainIdx)==m.queryIdx]
    if len(good)<8:return 0,[],[]
    x=a.xy[[m.queryIdx for m in good]];y=b.xy[[m.trainIdx for m in good]]
    _,mask=cv2.estimateAffinePartial2D(x,y,method=cv2.RANSAC,ransacReprojThreshold=6.,maxIters=4000,confidence=.999)
    if mask is None:return 0,[],[]
    keep=mask.ravel().astype(bool)
    return int(keep.sum()),x[keep].tolist(),y[keep].tolist()
def main():
    root=Path("melops-crops")
    out=Path("brain/lab/results/discovery");out.mkdir(parents=True,exist_ok=True)
    records=json.loads((root/"manifest.json").read_text())
    rows=[r for r in records if r["split"]=="test"][:100]
    data={}
    for i,r in enumerate(rows):
        with Image.open(root/r["file"]) as im:
            gray=prepare(np.asarray(im.convert("L")),frame=False)[0]
        data[i]=(gray,extract(gray))
    scores=[]
    for i,j in itertools.combinations(data,2):
        if rows[i]["side"]!=rows[j]["side"]:continue
        s,a,b=compare(data[i][1],data[j][1])
        scores.append((s,i,j,a,b))
    scores.sort(key=lambda t:(-t[0],t[1],t[2]))
    report=[]
    for rank,(s,i,j,a,b) in enumerate(scores[:12],1):
        ra,rb=rows[i],rows[j]
        confirmed=ra["identity"]==rb["identity"]
        report.append({"rank":rank,"score":s,"image_a":ra["image_id"],"image_b":rb["image_id"],"date_a":ra["date"],"date_b":rb["date"],"side":ra["side"],"label_match":confirmed})
        if rank<=3 and s>0:
            x,y=data[i][0],data[j][0]
            panel=Image.new("RGB",(x.shape[1]+y.shape[1],max(x.shape[0],y.shape[0])+48),"#111820")
            panel.paste(Image.fromarray(x).convert("RGB"),(0,48))
            panel.paste(Image.fromarray(y).convert("RGB"),(x.shape[1],48))
            d=ImageDraw.Draw(panel)
            d.text((12,10),f"Rank {rank} | {s} verified connections | public Melops CC BY 4.0",fill="white")
            d.text((12,26),f"{ra['image_id']} / {rb['image_id']} | labels match: {confirmed}",fill="white")
            for p,q in zip(a,b):
                d.line((p[0],p[1]+48,q[0]+x.shape[1],q[1]+48),fill="#52e5c4",width=1)
            panel.save(out/f"pair-{rank}.png")
    result={"photos":len(rows),"pairs_compared":len(scores),"ranked_candidates":report,"source":"https://doi.org/10.5281/zenodo.17404087","note":"Public licensed Melops, not Slovak carp. Side metadata used; identities used only after scoring. Scores are inlier counts, not probabilities."}
    (out/"report.json").write_text(json.dumps(result,indent=2))
    print(json.dumps(result))
if __name__=="__main__":main()
