"""Brain 2 research orchestrator. Explicit evidence, bounded gallery, no auto-enrollment."""
from dataclasses import dataclass
from .multiregion import compare_regions
from .model_registry import pair_score
from .evidence_network import evidence_score

@dataclass
class MemoryRecord:
    identity: str
    observation: str
    species: str
    side: str
    regions: dict

class Brain2:
    def __init__(self, metric=None, max_records=200, evidence=None):
        self.metric=metric
        self.evidence=evidence
        self.max_records=max_records
        self.records=[]
    def remember(self, record, *, confirmed=False):
        if not confirmed: raise ValueError("Manual confirmation required")
        if record.side not in ("left","right") or not record.regions: raise ValueError("Invalid reference")
        if any(r.observation==record.observation for r in self.records): raise ValueError("Duplicate observation")
        if len(self.records)>=self.max_records: raise ValueError("Gallery capacity reached")
        self.records.append(record)
    def think(self, regions, species, side, *, exclude_observation=None, policy=None):
        trace=[{"stage":"vision","regions":sorted(regions)}]
        if side not in ("left","right") or not regions:
            return {"status":"insufficient_evidence","candidates":[],"trace":trace}
        best={}
        for r in self.records:
            if r.species!=species or r.side!=side or r.observation==exclude_observation:continue
            ev=compare_regions(regions,r.regions)
            if not ev["usable_regions"]:continue
            neural={};fusion={}
            if self.metric is not None:
                for name in ev["regions"]:
                    neural[name]=pair_score(regions[name].des,r.regions[name].des,self.metric)
                    if self.evidence is not None:
                        n=min(len(regions[name]),len(r.regions[name]))
                        s=ev["regions"][name]
                        if 0<=s<=n and n>=8:fusion[name]=evidence_score(s,n,neural[name],self.evidence)
            row={"identity":r.identity,"observation":r.observation,"score":ev["best_region_score"],"regions":ev["regions"],"neural":neural,"evidence_network":fusion}
            if r.identity not in best or row["score"]>best[r.identity]["score"]:best[r.identity]=row
        ranked=sorted(best.values(),key=lambda x:(-x["score"],x["identity"]))
        trace.append({"stage":"memory","compared_identities":len(ranked)})
        if not ranked:
            return {"status":"no_reference","candidates":[],"trace":trace}
        margin=ranked[0]["score"]-ranked[1]["score"] if len(ranked)>1 else None
        trace.append({"stage":"decision","margin":margin,"neural_role":"advisory_only","policy":"research"})
        status="manual_review"
        # Policy thresholds must be supplied by an offline validation experiment.
        # Even with policy, results are suggestions, never identity writes.
        if policy is not None and margin is not None:
            if ranked[0]["score"]>=policy["min_score"] and margin>=policy["min_margin"]:
                status="suggest_match"
            elif ranked[0]["score"]<policy["min_score"]:
                status="no_reliable_match"
            else:status="ambiguous"
        return {"status":status,"candidates":ranked[:5],"trace":trace}
