"""Measure long-term retrieval with one versus multiple historical references.
No future observations in gallery; identities reserved globally for unknown queries.
Research on Melops only, no automatic model activation.
"""
import json,collections,datetime
from pathlib import Path
import numpy as np
from PIL import Image
from supina_brain.features import prepare,extract
from supina_brain.verify import inliers
def main():
    root=Path("melops-crops")
    rows=json.loads((root/"manifest.json").read_text())
    groups=collections.defaultdict(list)
    for r in rows:
        if r["split"]=="test":groups[r["identity"],r["side"]].append(r)
    groups={k:sorted(v,key=lambda r:r["date"]) for k,v in groups.items()}
    ids=sorted({k[0] for k in groups}); known=set(ids[:len(ids)*2//3])
    cache={}
    def enc(r):
        if r["file"] not in cache:
            with Image.open(root/r["file"]) as im:cache[r["file"]]=extract(prepare(np.asarray(im.convert("L")),frame=False)[0])
        return cache[r["file"]]
    result=[]
    for (fid,side),seq in groups.items():
        for q in seq[1:]:
            date=q["date"]
            refs={g:[r for r in s if r["date"]<date] for (g,b),s in groups.items() if b==side and g in known}
            refs={g:s for g,s in refs.items() if s}
            if len(refs)<2 or (fid in known and fid not in refs):continue
            f=enc(q); scores={g:[inliers(f,enc(r)) for r in s] for g,s in refs.items()}
            a=max(scores,key=lambda g:(scores[g][0],g));b=max(scores,key=lambda g:(max(scores[g]),g))
            result.append({"query":q["image_id"],"known":fid in known,"single_correct":a==fid,"multi_correct":b==fid,"single_score":scores[a][0],"multi_score":max(scores[b]),"gallery_identities":len(refs),"extra_references":sum(len(s)-1 for s in refs.values())})
    known_rows=[r for r in result if r["known"]];unknown=[r for r in result if not r["known"]]
    if not known_rows or not unknown:raise ValueError("Insufficient queries")
    report={"known_queries":len(known_rows),"unknown_queries":len(unknown),"single_top1":float(np.mean([r["single_correct"] for r in known_rows])),"multi_top1":float(np.mean([r["multi_correct"] for r in known_rows])),"unknown_single_max":max(r["single_score"] for r in unknown),"unknown_multi_max":max(r["multi_score"] for r in unknown),"rows":result,"note":"Exploratory historical-only gallery; no calibrated acceptance rule; same reused Melops test identities."}
    Path("brain/lab/results/brain2-historical-memory.json").write_text(json.dumps(report,indent=2));print({k:v for k,v in report.items() if k!="rows"})
if __name__=="__main__":main()
