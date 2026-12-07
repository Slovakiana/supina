"""Local staging memory for confirmed descriptors. No uploaded photos, no pickle.
One database per trusted server; owner is supplied by authenticated service only.
"""
import io,sqlite3
from pathlib import Path
import numpy as np
from .features import Features
from .brain2 import MemoryRecord
from .multiregion import REGIONS
class PersistentMemory:
    def __init__(self,path):
        self.path=Path(path)
        with sqlite3.connect(self.path) as db:
            db.execute("CREATE TABLE IF NOT EXISTS records(owner TEXT NOT NULL, observation TEXT NOT NULL, identity TEXT NOT NULL, species TEXT NOT NULL, side TEXT NOT NULL, descriptor BLOB NOT NULL, PRIMARY KEY(owner,observation))")
    def add(self,owner,record,confirmed=False):
        if not confirmed or not owner or record.side not in ("left","right"):raise ValueError("Confirmed owner-scoped record required")
        if not record.regions or not set(record.regions)<=set(REGIONS):raise ValueError("Invalid regions")
        arrays={}
        for name,f in record.regions.items():
            xy=np.asarray(f.xy,dtype=np.float32);des=np.asarray(f.des,dtype=np.float32)
            if xy.ndim!=2 or xy.shape[1]!=2 or des.shape!=(len(xy),128) or not 8<=len(xy)<=10000 or not np.isfinite(xy).all() or not np.isfinite(des).all():raise ValueError("Invalid descriptor")
            arrays[name+"_xy"]=xy;arrays[name+"_des"]=des
        buf=io.BytesIO();np.savez(buf,**arrays)
        with sqlite3.connect(self.path) as db:
            db.execute("INSERT INTO records VALUES (?,?,?,?,?,?)",(owner,record.observation,record.identity,record.species,record.side,buf.getvalue()))
    def load(self,owner,species,side,limit=200):
        if not owner:raise ValueError("Owner required")
        with sqlite3.connect(self.path) as db:
            rows=db.execute("SELECT observation,identity,descriptor FROM records WHERE owner=? AND species=? AND side=? ORDER BY observation LIMIT ?",(owner,species,side,min(max(int(limit),1),201))).fetchall()
        if len(rows)>200:raise ValueError("Gallery limit exceeded")
        result=[]
        for obs,fid,blob in rows:
            with np.load(io.BytesIO(blob),allow_pickle=False) as z:
                regions={n:Features(z[n+"_xy"],z[n+"_des"]) for n in REGIONS if n+"_xy" in z}
            result.append(MemoryRecord(fid,obs,species,side,regions))
        return result
