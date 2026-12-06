"""Public presentation console: recorded evidence, not simulated activity."""
import base64, json, io
from PIL import Image
from social_card import card
from pathlib import Path
import pandas as pd
import altair as alt
import streamlit as st
ROOT=Path(__file__).parent/"results"
TEAL="#58ead3"
def read(name):
    p=ROOT/name
    return json.loads(p.read_text(encoding="utf-8")) if p.exists() else {}
def render():
    report=read("latest.json"); mlp=read("learning.json"); cnn=read("vision.json"); hybrid=read("hybrid.json")
    if not report: return
    st.markdown("""<style>
    .signal{border:1px solid #28565c;border-radius:16px;padding:22px;background:radial-gradient(ellipse at 85% 0%,#174b50,#0a1924 70%);margin:12px 0}
    .signal strong{font-size:clamp(23px,5vw,39px);color:#e2fff7;display:block;line-height:1.15}
    .signal small{color:#58ead3;font:12px monospace;letter-spacing:2px}
    .signal p{color:#b4d2d7;margin:12px 0 0}
    </style><div class="signal"><small>RESEARCH SYSTEM / EVIDENCE ONLINE</small><strong>Every fish has a signature.</strong><p>Šupina extracts, compares and learns individual scale patterns. Actual recorded experiments · no simulated live activity.</p></div>""",unsafe_allow_html=True)
    a,b=st.columns(2);a.metric("Research identities",report["identities"]);b.metric("Scale observations",report["photos"])
    c,d=st.columns(2);c.metric("Measured relationships",len(report.get("similarities",[])));d.metric("Trained neural models",int(bool(mlp))+int(bool(cnn)))
    st.caption("Public research dataset · not production catches · published run "+str(report["run_id"]))
    st.markdown("### 01 / DECISION REPLAY")
    df=pd.DataFrame(report["rows"])
    zones=sorted(df.roi.unique()) if "roi" in df else [report["roi"]]
    zone=st.radio("Scale region",zones,horizontal=True,key="replay_zone")
    if "roi" in df: df=df[df.roi==zone]
    method=st.radio("Reference memory",sorted(df.method.unique()),horizontal=True,key="replay_method")
    df=df[df.method==method]
    session=st.selectbox("Observation session",sorted(df.session.unique()),key="replay_session")
    df=df[df.session==session]
    fish=st.selectbox("Test identity",sorted(df.fish.unique()),key="replay_fish")
    row=df[df.fish==fish].iloc[0]
    score=int(row.score); rival=int(row.unknown_score)
    a,b,c=st.columns(3);a.metric("Best match",str(row.predicted));b.metric("Verified points",score);c.metric("Best foreign score",rival)
    bars=pd.DataFrame({"candidate":["Top candidate","Best foreign identity"],"points":[score,rival]})
    st.altair_chart(alt.Chart(bars).mark_bar(cornerRadiusEnd=6,color=TEAL).encode(x=alt.X("points:Q",title="Geometrically verified points"),y=alt.Y("candidate:N",sort=None,title=None),tooltip=["candidate","points"]).properties(height=100).configure(background="#091923"),use_container_width=True)
    st.success("Recorded top-1 result: correct identity" ) if row.correct else st.warning("Recorded top-1 result: incorrect identity")
    st.caption("Replay of actual stored measurements, not live inference. A closed-gallery winner is not proof of identity. Foreign score can equal the winner when the prediction is wrong.")
    if report.get("example"):
        e=report["example"]
        st.markdown("### 02 / SCALE FORENSICS")
        st.image(base64.b64decode(e["image"]),caption=f"Separate recorded ROI1 example · {e['actual']} → {e['predicted']} · {e['verified']} verified connections")
        st.caption("Actual matching visualization. This image is a fixed example, not necessarily the selected replay.")
        poster=card(Image.open(io.BytesIO(base64.b64decode(e["image"]))),e["verified"],"Recorded scale comparison","Public dataset / Zenodo 7654255 / CC BY 4.0")
        st.download_button("Download social card · 1080 × 1350",poster,"supina-research.png","image/png",key="public_poster")
    st.markdown("### 03 / LEARNED INTELLIGENCE")
    if mlp:
        a,b=st.columns(2);a.metric("Neural metric TOP-1",f"{mlp['test_top1']*100:.2f}%",delta=f"{(mlp['test_top1']-mlp['baseline_top1'])*100:.2f} pp");b.metric("Pair ROC AUC",f"{mlp['test_pair_auc']:.3f}")
        st.caption("MLP vs Euclidean descriptor baseline; six held-out fish. Pair false acceptance is not gallery rejection.")
    if cnn:
        a,b=st.columns(2);a.metric("Vision CNN TOP-1",f"{cnn['test_top1']*100:.2f}%");b.metric("Visual embedding","64D")
        st.caption("CNN trained from pixels, six held-out fish. Research candidate, not deployed.")
    st.markdown("### NEURAL SPACE / learned visual signatures")
    v2=read("vision-v2.json")
    choices={"CNN v0.1":cnn,"Transfer v0.2":v2}
    choices={k:v for k,v in choices.items() if v}
    if choices:
        import numpy as np
        from sklearn.decomposition import PCA
        name=st.radio("Neural generation",list(choices),horizontal=True,key="present_neural_generation")
        v=choices[name]
        samples=[p for p in v.get("embeddings",[]) if p["roi"]==zone]
        if len(samples)>=2:
            arr=np.asarray([p["embedding"] for p in samples])
            projection=PCA(n_components=2)
            xy=projection.fit_transform(arr)
            pts=pd.DataFrame({"x":xy[:,0],"y":xy[:,1],"identity":[p["identity"] for p in samples],"session":[p["session"] for p in samples]})
            edges=[]
            for fid,g in pts.groupby("identity"):
                cx,cy=g.x.mean(),g.y.mean()
                for p in g.itertuples():
                    edges.append({"x":p.x,"y":p.y,"cx":cx,"cy":cy,"identity":fid})
            palette=["#58ead3","#829cdb","#ffba69","#ed8aca","#d5ed80","#f4f8ff"]
            colors=alt.Color("identity:N",scale=alt.Scale(range=palette),title="Fish identity")
            base=alt.Chart(pd.DataFrame(edges)).mark_rule(opacity=.38,strokeWidth=1.5).encode(x=alt.X("x:Q",axis=None),y=alt.Y("y:Q",axis=None),x2="cx:Q",y2="cy:Q",color=colors)
            halos=alt.Chart(pts).mark_circle(size=600,opacity=.12).encode(x="x:Q",y="y:Q",color=colors)
            dots=alt.Chart(pts).mark_circle(size=130,stroke="#e1fff6",strokeWidth=.7).encode(x="x:Q",y="y:Q",color=colors,tooltip=["identity","session"])
            st.altair_chart((base+halos+dots).properties(height=380).configure_view(stroke=None).configure(background="#091923").configure_legend(labelColor="#b9d8e1",titleColor="#b9d8e1"),use_container_width=True)
            st.caption(f"PCA of measured 64D embeddings / {projection.explained_variance_ratio_.sum()*100:.1f}% variance shown. Links connect each observation to its true-label centroid, not neural connections.")
        loss=pd.DataFrame({"epoch":range(1,len(v["loss_curve"])+1),"loss":v["loss_curve"]})
        st.altair_chart(alt.Chart(loss).mark_line(color=TEAL,point=True).encode(x="epoch:Q",y="loss:Q",tooltip=["epoch","loss"]).properties(height=180).configure(background="#091923"),use_container_width=True)
        st.metric("Selected model / test TOP-1",f"{v['test_top1']*100:.2f}%")
        if v2:
            st.caption("Generations use the same exploratory test split; not independent final validation.")
    st.markdown("### 04 / IDENTITY MEMORY")
    history=pd.DataFrame(report["rows"])
    if "roi" in history: history=history[history.roi==zone]
    history=history[history.fish==fish]
    a,b=st.columns(2)
    a.metric("Research identity",str(fish))
    b.metric("Test observation sessions",history.session.nunique())
    st.altair_chart(alt.Chart(history).mark_line(point=True,strokeWidth=3).encode(x=alt.X("session:O",title="Observation session"),y=alt.Y("score:Q",title="Verified points"),color=alt.Color("method:N",scale=alt.Scale(domain=["Pôvodná galéria","Rastúca galéria"],range=["#829cdb",TEAL]),title="Memory"),tooltip=["session","method","score","predicted","correct"]).properties(height=240).configure(background="#091923"),use_container_width=True)
    st.caption("Actual historical measurements for the selected fish and scale region. Session 01 supplies references; sessions 02–04 are queries.")
    if hybrid:
        st.markdown("### 05 / HYBRID VALIDATION")
        a,b=st.columns(2)
        a.metric("Geometry TOP-1",f"{hybrid['baseline']['top1']*100:.2f}%")
        b.metric("Hybrid TOP-1",f"{hybrid['hybrid']['top1']*100:.2f}%")
        a,b=st.columns(2)
        a.metric("Known accepted",f"{hybrid['hybrid']['known_accept']*100:.2f}%")
        b.metric("Simulated unknown accepted",f"{hybrid['hybrid']['simulated_unknown_accept']*100:.2f}%")
        st.caption(f"Validation-selected neural weight: {hybrid['alpha']}. Test: {hybrid['test_queries']} queries, {hybrid['test_identities']} identities. No independent field validation.")
        if hybrid["alpha"]==0:
            st.info("Geometry retained: the validation procedure selected zero neural contribution. No hybrid improvement demonstrated.")
    st.markdown("### 06 / MODEL CONTROL")
    v2=read("vision-v2.json")
    if v2:
        st.metric("Vision transfer v0.2 / TOP-1",f"{v2['test_top1']*100:.2f}%",delta=f"{(v2['test_top1']-cnn['test_top1'])*100:.2f} pp" if cnn else None)
        st.caption("Frozen ResNet18 + learned projection. Exploratory comparison on reused test identities.")
    st.markdown("#### System readiness")
    st.table(pd.DataFrame([
        {"Subsystem":"Research compute","State":"Published evidence"},
        {"Subsystem":"Neural weights","State":"Research candidates"},
        {"Subsystem":"Persistent memory","State":"Staging integration / not connected here"},
        {"Subsystem":"Mobile API","State":"Deployment required"},
        {"Subsystem":"Automatic model promotion","State":"Disabled"}
    ]))
    st.caption("Configuration status, not live infrastructure monitoring. No private memory is queried in public mode.")
    st.table(pd.DataFrame([{"Engine":"Geometry / RootSIFT","Role":"Research reference"},{"Engine":"Neural metric MLP","Role":"Trained candidate" if mlp else "Awaiting report"},{"Engine":"Vision CNN","Role":"Trained candidate" if cnn else "Awaiting report"},{"Engine":"Hybrid","Role":"Evaluated / research only" if hybrid else "Awaiting validation"}]))
    st.caption("No candidate has been promoted to production. Field-photo validation is required.")
    st.markdown("[Public dataset · CC BY 4.0](https://zenodo.org/records/7654255) · [Compute logs](https://github.com/Slovakiana/supina/actions)")
