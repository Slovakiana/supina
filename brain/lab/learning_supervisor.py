"""Post-training audit of known research protocols. Never activates weights.

The existing test cohorts have already been inspected; these reports are
retrospective evidence, not a fresh validation or promotion experiment.
"""
import hashlib
import json
import math
import sys
from pathlib import Path

def read_report(folder):
    folder=Path(folder)
    return json.loads((folder/"report.json").read_text())

def digest(path):
    return hashlib.sha256(Path(path).read_bytes()).hexdigest()

def verified(folder,filename,expected):
    if not isinstance(expected,str) or len(expected)!=64 or digest(Path(folder)/filename)!=expected:
        raise ValueError("Artifact digest mismatch")

def rate(value):
    if isinstance(value,bool) or not isinstance(value,(int,float)) or not math.isfinite(value) or not 0<=value<=1:
        raise ValueError("Invalid metric")
    return float(value)

def decision_evidence(report):
    baseline=report["results"]["cosine_baseline"]
    candidate=report["results"]["learned_evidence"]
    blockers=[]
    comparison={}
    for split in ("validation","test"):
        b,c=baseline[split],candidate[split]
        for k in ("known_queries","unknown_queries"):
            if type(b[k]) is not int or b[k]<=0 or b[k]!=c[k]:
                raise ValueError("Unequal evaluation counts")
        keys=("known_correct_accept","known_wrong_accept","unknown_accept","second_region_requested")
        delta={k:rate(c[k])-rate(b[k]) for k in keys}
        comparison[split]=delta
        for k in keys[1:]:
            if delta[k]>1e-9:blockers.append(f"{split}:{k}:regression")
        if delta[keys[0]]<-1e-9:blockers.append(f"{split}:known_correct_accept:regression")
    if comparison["validation"]["known_correct_accept"]<=0:
        blockers.append("validation:no_improvement")
    return dict(decision="retain_baseline" if blockers else "eligible_for_independent_validation",blockers=blockers,deltas=comparison)

def count_metric(item):
    n,c=item["queries"],item["correct"]
    if type(n) is not int or type(c) is not int or n<1 or not 0<=c<=n or abs(rate(item["top1"])-c/n)>1e-9:
        raise ValueError("Inconsistent metric counts")
    return n,c

def decision_replay(report):
    groups=[report[k] for k in ("old_ids","new_ids","validation_ids","test_ids")]
    all_ids=[i for g in groups for i in g]
    if len(all_ids)!=len(set(all_ids)) or any(not g for g in groups):
        raise ValueError("Identity leakage or empty group")
    if "04" in report["fit_sessions"]:raise ValueError("Evaluation session leaked")
    results=report["results"]
    initial=results["initial"]["metrics"]
    audits={}
    for mode in ("new_only","replay"):
        m=results[mode]["metrics"];deltas={}
        for key in ("old","new","combined","validation","test"):
            n,c=count_metric(initial[key]);nn,cc=count_metric(m[key])
            if n!=nn:raise ValueError("Unequal cohort sizes")
            deltas[key]=(cc-c)/n
        blockers=[]
        if deltas["old"]<0:blockers.append("old_identity_regression")
        if deltas["new"]<=0:blockers.append("no_new_identity_gain")
        if deltas["validation"]<0:blockers.append("validation_regression")
        if deltas["combined"]<0:blockers.append("combined_gallery_regression")
        if deltas["test"]<0:blockers.append("test_regression")
        audits[mode]=dict(decision="retain_initial" if blockers else "eligible_for_independent_validation",blockers=blockers,deltas=deltas)
    return audits

def main(encoder_folder,evidence_folder,continual_folder,agent_folder,out):
    encoder=read_report(encoder_folder);evidence=read_report(evidence_folder)
    continual=read_report(continual_folder)
    verified(encoder_folder,"weights.safetensors",encoder["weight_sha256"])
    verified(evidence_folder,"evidence.safetensors",evidence["evidence_digest"])
    if evidence["encoder_digest"]!=encoder["weight_sha256"]:raise ValueError("Encoder version mismatch")
    for mode in ("new_only","replay"):
        verified(continual_folder,mode+".safetensors",continual["results"][mode]["digest"])
    agent=json.loads((Path(agent_folder)/"agent-verification.json").read_text())
    if agent["status"]!="verified_research_agent" or agent["encoder_digest"]!=encoder["weight_sha256"]:raise ValueError("Agent verification mismatch")
    for k,v in agent["metrics"].items():
        if abs(rate(v)-rate(evidence["results"]["learned_evidence"]["test"][k]))>1e-9:raise ValueError("Agent report disagreement")
    payload=dict(status="retrospective_research_audit",evidence=decision_evidence(evidence),continual=decision_replay(continual),encoder_digest=encoder["weight_sha256"],evidence_digest=evidence["evidence_digest"],automatic_activation=False,production_ready=False,reason="Previously examined controlled cohort; independent field validation and audited new-data trainer required.")
    Path(out).write_text(json.dumps(payload,indent=2))
    print(json.dumps(payload),flush=True)

if __name__=="__main__":main(*sys.argv[1:])
