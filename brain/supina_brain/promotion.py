"""Conservative candidate gate. Research metrics alone cannot authorize production."""
import math

def assess(report, baseline, *, min_identities=50, max_unknown_accept=.01):
    reasons=[]
    if report.get("protocol_id") is None or report.get("protocol_id")!=baseline.get("protocol_id"):
        reasons.append("different_or_missing_evaluation_protocol")
    if report.get("dataset_kind")!="independent_field_photos":
        reasons.append("field_validation_required")
    if report.get("identity_disjoint") is not True:
        reasons.append("identity_isolation_not_verified")
    if report.get("unknown_protocol")!="independent_unknown_identities":
        reasons.append("independent_unknown_gallery_test_required")
    n=report.get("test_identities")
    if not isinstance(n,int) or isinstance(n,bool) or n<min_identities:
        reasons.append("insufficient_test_identities")
    def rate(d,k):
        v=d.get(k)
        if isinstance(v,(int,float)) and not isinstance(v,bool) and math.isfinite(v) and 0<=v<=1:return v
        return None
    for key in ("top1","known_accept","unknown_accept"):
        c,b=rate(report,key),rate(baseline,key)
        if c is None or b is None:
            reasons.append("missing_or_invalid_"+key)
        elif (key=="unknown_accept" and (c>b or c>max_unknown_accept)) or (key!="unknown_accept" and c<b):
            reasons.append("regression_or_limit_"+key)
    return {"status":"eligible_for_manual_review" if not reasons else "research_only","reasons":reasons,"automatic_activation":False}
