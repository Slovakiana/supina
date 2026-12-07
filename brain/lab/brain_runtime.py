"""Local operator-driven research brain. No remote writes or automatic identity confirmation."""
import argparse,hashlib,io,json,sqlite3
from datetime import datetime,timezone
from pathlib import Path
import cv2
import numpy as np
import torch
from PIL import Image
from safetensors.torch import load_file
from train_carp_neural import CarpEncoder
from carp_neural_memory import NeuralMemory

DIGEST="790eb7e2ed3d801c88639fe37078d3588cf9e635d5289b7ea441efe84cfdfdc5"
REGIONS=("ROI1","ROI2")

class Brain:
    def __init__(self,folder,database):
        folder=Path(folder);file=folder/"weights.safetensors"
        self.digest=hashlib.sha256(file.read_bytes()).hexdigest()
        if self.digest!=DIGEST:raise ValueError("Unapproved research encoder")
        torch.set_num_threads(2)
        self.model=CarpEncoder();self.model.load_state_dict(load_file(str(file)),strict=True);self.model.eval()
        self.db=Path(database);self.db.parent.mkdir(parents=True,exist_ok=True)
        with self.connect() as db:
            db.executescript("""
            CREATE TABLE IF NOT EXISTS experience(model TEXT, event TEXT, side TEXT, region TEXT, sha TEXT, vector BLOB, identity TEXT, evidence TEXT,
            PRIMARY KEY(model,event,region), UNIQUE(model,sha));
            CREATE TABLE IF NOT EXISTS journal(id INTEGER PRIMARY KEY, ts TEXT NOT NULL, kind TEXT NOT NULL, detail TEXT NOT NULL);
            """)
        self.log("READY",{"encoder":self.digest,"scope":"aligned_carp_roi_research"})
    def connect(self):return sqlite3.connect(self.db,timeout=10)
    def log(self,kind,detail,db=None):
        def write(conn):conn.execute("INSERT INTO journal(ts,kind,detail) VALUES(?,?,?)",(datetime.now(timezone.utc).isoformat(),kind,json.dumps(detail,ensure_ascii=False)))
        if db is not None:write(db)
        else:
            with self.connect() as conn:write(conn)
    def embed(self,raw):
        if not 0<len(raw)<=15*1024*1024:raise ValueError("Image size")
        with Image.open(io.BytesIO(raw)) as im:
            if im.format not in ("JPEG","PNG","WEBP") or im.width*im.height>25000000:raise ValueError("Image format or dimensions")
            im.verify()
        image=cv2.imdecode(np.frombuffer(raw,np.uint8),cv2.IMREAD_GRAYSCALE)
        if image is None:raise ValueError("Invalid image")
        image=cv2.resize(image,(160,128),interpolation=cv2.INTER_AREA)
        with torch.inference_mode():return self.model(torch.from_numpy(image).float()[None,None]/255)[0].numpy()
    def observe(self,event,side,region,raw):
        if not event or len(event)>128 or side not in ("left","right") or region not in REGIONS:raise ValueError("Invalid observation")
        sha=hashlib.sha256(raw).hexdigest();vector=self.embed(raw)
        with self.connect() as db:
            db.execute("BEGIN IMMEDIATE")
            existing=db.execute("SELECT side,identity FROM experience WHERE model=? AND event=?",(self.digest,event)).fetchall()
            if any(s!=side or i is not None for s,i in existing):raise ValueError("Event already confirmed or side mismatch")
            if db.execute("SELECT COUNT(*) FROM experience WHERE model=?",(self.digest,)).fetchone()[0]>=2000:raise ValueError("Local experience limit")
            db.execute("INSERT INTO experience VALUES(?,?,?,?,?,?,NULL,NULL)",(self.digest,event,side,region,sha,vector.astype("<f4").tobytes()))
            self.log("PERCEPTION",{"event":event,"side":side,"region":region,"image_sha256":sha,"dimensions":256},db)
        return self.assess(event)
    def assess(self,event):
        with self.connect() as db:
            observed=db.execute("SELECT side,region,vector,identity FROM experience WHERE model=? AND event=? ORDER BY region",(self.digest,event)).fetchall()
            if not observed:raise ValueError("Unknown event")
            side=observed[0][0]
            rows=db.execute("SELECT event,region,identity,vector FROM experience WHERE model=? AND side=? AND identity IS NOT NULL AND event<>?",(self.digest,side,event)).fetchall()
        if observed[0][3] is not None:
            return dict(action="confirmed",identity=observed[0][3],automatic_identity_write=False)
        memory=NeuralMemory(self.digest,capacity=2000)
        for e,z,f,v in rows:memory.remember(f,e+"/"+z,z,np.frombuffer(v,dtype="<f4"),model_digest=self.digest,confirmed=True)
        rankings={}
        for _,z,v,_ in observed:
            result=memory.search(np.frombuffer(v,dtype="<f4"),z,model_digest=self.digest,top=4)
            rankings[z]=result["candidates"]
        # The strongest verified research policy is cosine-based, not the rejected EvidenceNet.
        # Only the exact three-identity, single-reference-per-region protocol has measured thresholds.
        # Never extrapolate it to larger or growing galleries.
        eligible=len(rows)==6 and set(rankings)=={"ROI1","ROI2"} and all(len(v)==3 for v in rankings.values())
        proposed=None;reason="insufficient_or_out_of_scope"
        if not rows:action="request_confirmed_reference"
        elif len(observed)==1:action="request_other_region"
        else:
            action="request_manual_review"
            if eligible:
                a={c["identity"]:c["cosine_similarity"] for c in rankings["ROI1"]}
                b={c["identity"]:c["cosine_similarity"] for c in rankings["ROI2"]}
                if set(a)==set(b):
                    scores={f:(a[f]+b[f])/2 for f in a}
                    best=max(sorted(scores),key=scores.get)
                    # Conservative second-region threshold from the verified cosine experiment.
                    if scores[best]>=.55:
                        proposed=best;action="propose_identity_for_review";reason="two_region_similarity"
        result=dict(action=action,reason=reason,proposed_identity=proposed,rankings=rankings,unknown_hypothesis=True,automatic_identity_write=False,calibrated_probability=False)
        self.log("DECISION",{"event":event,"action":action,"reason":reason,"proposed_identity":proposed})
        return result
    def confirm(self,event,identity,evidence):
        if not identity.strip() or not evidence.strip() or len(identity)>128 or len(evidence)>512:raise ValueError("Identity and independent verification reference required")
        with self.connect() as db:
            db.execute("BEGIN IMMEDIATE")
            rows=db.execute("SELECT identity FROM experience WHERE model=? AND event=?",(self.digest,event)).fetchall()
            if not rows or any(row[0] is not None for row in rows):raise ValueError("Unknown or already confirmed event")
            db.execute("UPDATE experience SET identity=?,evidence=? WHERE model=? AND event=?",(identity,evidence,self.digest,event))
            self.log("MEMORY",{"event":event,"identity":identity,"observations":len(rows),"source":"operator_confirmed"},db)
        return {"action":"remembered","identity":identity,"weight_update":False}
    def status(self):
        with self.connect() as db:
            count,confirmed,identities=db.execute("SELECT COUNT(*),COUNT(identity),COUNT(DISTINCT identity) FROM experience WHERE model=?",(self.digest,)).fetchone()
        return dict(model_digest=self.digest,observations=count,confirmed_observations=confirmed,identities=identities,learning_state="waiting_for_audited_training_images",scope="local_research",automatic_activation=False)
    def events(self,limit=100):
        with self.connect() as db:
            rows=db.execute("SELECT ts,kind,detail FROM journal ORDER BY id DESC LIMIT ?",(min(max(limit,1),500),)).fetchall()
        return [dict(time=t,kind=k,detail=json.loads(d)) for t,k,d in reversed(rows)]

def main():
    p=argparse.ArgumentParser(description="Šupina Brain local research runtime")
    p.add_argument("--weights",required=True);p.add_argument("--db",default="brain-state/brain.sqlite")
    sub=p.add_subparsers(dest="command",required=True)
    s=sub.add_parser("observe");s.add_argument("event");s.add_argument("side",choices=["left","right"]);s.add_argument("region",choices=REGIONS);s.add_argument("image",type=Path)
    s=sub.add_parser("assess");s.add_argument("event")
    s=sub.add_parser("confirm");s.add_argument("event");s.add_argument("identity");s.add_argument("--evidence",required=True)
    sub.add_parser("status");sub.add_parser("events")
    a=p.parse_args();brain=Brain(a.weights,a.db)
    if a.command=="observe":
        if a.image.stat().st_size>15*1024*1024:raise ValueError("Image too large")
        result=brain.observe(a.event,a.side,a.region,a.image.read_bytes())
    elif a.command=="assess":result=brain.assess(a.event)
    elif a.command=="confirm":result=brain.confirm(a.event,a.identity,a.evidence)
    elif a.command=="status":result=brain.status()
    else:result=brain.events()
    print(json.dumps(result,ensure_ascii=False,indent=2))
if __name__=="__main__":main()
