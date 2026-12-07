"""Research-only memory for CarpEncoder embeddings; no production writes."""
from dataclasses import dataclass
import numpy as np

@dataclass(frozen=True)
class Observation:
    identity: str
    observation: str
    region: str
    embedding: np.ndarray

class NeuralMemory:
    def __init__(self, model_digest: str, capacity=2000):
        if len(model_digest)!=64 or any(c not in "0123456789abcdef" for c in model_digest):
            raise ValueError("Invalid model digest")
        if not 1<=capacity<=10000:raise ValueError("Invalid capacity")
        self.model_digest=model_digest
        self.capacity=capacity
        self._records={}
    def _vector(self,embedding,model_digest):
        if model_digest!=self.model_digest:raise ValueError("Model version mismatch")
        x=np.asarray(embedding,dtype=np.float32)
        if x.shape!=(256,) or not np.isfinite(x).all():raise ValueError("Invalid embedding")
        norm=float(np.linalg.norm(x))
        if not np.isfinite(norm) or norm<1e-8:raise ValueError("Invalid norm")
        return (x/norm).copy()
    def remember(self, identity, observation, region, embedding, *, model_digest, confirmed=False):
        if confirmed is not True:raise ValueError("Independent human confirmation required")
        if not identity or not observation or region not in ("ROI1","ROI2"):raise ValueError("Invalid observation")
        if observation in self._records:raise ValueError("Duplicate observation")
        if len(self._records)>=self.capacity:raise ValueError("Memory capacity exceeded")
        self._records[observation]=Observation(identity,observation,region,self._vector(embedding,model_digest))
    def search(self, embedding, region, *, model_digest, exclude_observation=None, top=3):
        q=self._vector(embedding,model_digest)
        if region not in ("ROI1","ROI2") or not 1<=top<=20:raise ValueError("Invalid search")
        best={}
        for r in self._records.values():
            if r.region!=region or r.observation==exclude_observation:continue
            score=float(np.clip(q@r.embedding,-1,1))
            if r.identity not in best or score>best[r.identity]["cosine_similarity"]:
                best[r.identity]={"identity":r.identity,"observation":r.observation,"cosine_similarity":score}
        return {"status":"manual_review" if best else "insufficient_evidence","model_digest":self.model_digest,"candidates":sorted(best.values(),key=lambda x:(-x["cosine_similarity"],x["identity"]))[:top],"automatic_identity_write":False,"calibrated_probability":False}
