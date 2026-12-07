"""Local research memory; no production DB or automatic confirmation."""
import sqlite3
from pathlib import Path
import numpy as np
from carp_neural_memory import NeuralMemory

class NeuralStore:
    def __init__(self,path,model_digest,capacity=2000):
        self.path=Path(path)
        self.digest=model_digest
        self.capacity=capacity
        NeuralMemory(model_digest,capacity)
        with sqlite3.connect(self.path) as db:
            db.execute("CREATE TABLE IF NOT EXISTS embeddings (model TEXT NOT NULL, owner TEXT NOT NULL, observation TEXT NOT NULL, identity TEXT NOT NULL, region TEXT NOT NULL, vector BLOB NOT NULL, PRIMARY KEY(model,owner,observation))")
    def remember(self,owner,identity,observation,region,embedding,*,confirmed=False):
        if not owner:raise ValueError("Owner required")
        m=NeuralMemory(self.digest,self.capacity)
        m.remember(identity,observation,region,embedding,model_digest=self.digest,confirmed=confirmed)
        vector=m._records[observation].embedding.astype("<f4").tobytes()
        with sqlite3.connect(self.path) as db:
            db.execute("BEGIN IMMEDIATE")
            count=db.execute("SELECT COUNT(*) FROM embeddings WHERE model=? AND owner=?",(self.digest,owner)).fetchone()[0]
            if count>=self.capacity:raise ValueError("Memory capacity exceeded")
            db.execute("INSERT INTO embeddings VALUES (?,?,?,?,?,?)",(self.digest,owner,observation,identity,region,vector))
    def search(self,owner,embedding,region,*,exclude_observation=None,top=3):
        if not owner:raise ValueError("Owner required")
        m=NeuralMemory(self.digest,self.capacity)
        with sqlite3.connect(self.path) as db:
            rows=db.execute("SELECT identity,observation,region,vector FROM embeddings WHERE model=? AND owner=? LIMIT ?",(self.digest,owner,self.capacity+1)).fetchall()
        for identity,observation,r,vector in rows:
            m.remember(identity,observation,r,np.frombuffer(vector,dtype="<f4"),model_digest=self.digest,confirmed=True)
        return m.search(embedding,region,model_digest=self.digest,exclude_observation=exclude_observation,top=top)
