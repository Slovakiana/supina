"""Research controller, not a learned reasoning model or conscious agent."""
from dataclasses import dataclass
import math

@dataclass(frozen=True)
class Policy:
    model_digest: str
    minimum_similarity: float = .65
    minimum_margin: float = .0
    def __post_init__(self):
        if len(self.model_digest)!=64 or any(c not in "0123456789abcdef" for c in self.model_digest):
            raise ValueError("Invalid model digest")
        if not math.isfinite(self.minimum_similarity) or not -1<=self.minimum_similarity<=1:
            raise ValueError("Invalid similarity threshold")
        if not math.isfinite(self.minimum_margin) or not 0<=self.minimum_margin<=2:
            raise ValueError("Invalid margin")

class CognitiveCore:
    def __init__(self,store,policy):
        if store.digest!=policy.model_digest:
            raise ValueError("Policy and memory version mismatch")
        self.store=store
        self.policy=policy

    def assess(self,owner,observations):
        """One or two separately captured/verified anatomical ROI inputs.
        Caller must supply correctly aligned regions; no automatic ROI detection.
        Observations are (region, embedding) tuples, not confirmed identities.
        """
        observations=list(observations)
        if not 1<=len(observations)<=2:
            raise ValueError("Expected one or two regions")
        regions=[z for z,_ in observations]
        if len(set(regions))!=len(regions) or not set(regions)<={"ROI1","ROI2"}:
            raise ValueError("Duplicate or unknown region")
        evidence=[]
        for region,vector in observations:
            result=self.store.search(owner,vector,region,top=3)
            if result["model_digest"]!=self.policy.model_digest:
                raise ValueError("Evidence version mismatch")
            candidates=result["candidates"]
            first=candidates[0] if candidates else None
            margin=first["cosine_similarity"]-candidates[1]["cosine_similarity"] if len(candidates)>=2 else None
            supported=bool(first and margin is not None and first["cosine_similarity"]>=self.policy.minimum_similarity and margin>=self.policy.minimum_margin)
            evidence.append(dict(region=region,candidates=candidates,margin=margin,supported=supported))
        hypotheses=sorted({c["identity"] for e in evidence for c in e["candidates"]})
        winners={e["candidates"][0]["identity"] for e in evidence if e["supported"]}
        if not any(e["candidates"] for e in evidence):
            action="request_reference";reason="empty_gallery"
        elif len(winners)>1:
            action="request_manual_review";reason="conflicting_regions"
        elif len(observations)==1:
            action="request_other_region";reason="insufficient_independent_region_evidence"
        elif all(e["supported"] for e in evidence) and len(winners)==1:
            action="propose_identity_for_review";reason="concordant_region_rankings"
        else:
            action="request_manual_review";reason="weak_or_incomplete_evidence"
        return dict(action=action,reason=reason,proposed_identity=next(iter(winners)) if action=="propose_identity_for_review" else None,
                    hypotheses=[{"type":"known","identity":i} for i in hypotheses]+[{"type":"unknown"}],
                    evidence=evidence,model_digest=self.policy.model_digest,automatic_identity_write=False,
                    calibrated_probability=False,policy_type="handwritten_research_controller")
