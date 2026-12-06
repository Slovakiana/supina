"""Data-driven research dashboard. Public research only, no private gallery data."""
import base64
import json
from pathlib import Path
import math
import pandas as pd
import altair as alt
import streamlit as st

REPORT=Path(__file__).parent/"results"/"latest.json"
TEAL="#5af0d2"
BLUE="#829cdb"
BG="#091923"

def graph(df):
    # Radial topology is an identity/session diagram, not an embedding projection.
    ids=sorted(df.fish.astype(str).unique())
    sessions=sorted(df.session.astype(str).unique())
    if not ids: return
    nodes=[]; edges=[]
    for i,fid in enumerate(ids):
        a=2*math.pi*i/len(ids)-math.pi/2
        x,y=math.cos(a),math.sin(a)
        nodes.append(dict(x=x*.54,y=y*.54,kind="Identita",label=fid,size=110))
        for j,s in enumerate(sessions):
            row=df[(df.fish.astype(str)==fid)&(df.session.astype(str)==s)]
            if row.empty: continue
            score=float(row.score.max())
            radius=.72+.27*(j+1)/len(sessions)
            xx,yy=x*radius,y*radius
            nodes.append(dict(x=xx,y=yy,kind="Správna zhoda" if bool(row.correct.iloc[0]) else "Chyba",label=f"{fid} / {s} / {score:g} bodov",size=35+min(score,180)))
            edges.append(dict(x=x*.54,y=y*.54,x2=xx,y2=yy,score=score))
    nodes.append(dict(x=0,y=0,kind="Výskumné jadro",label="ROOTSIFT / RANSAC",size=440))
    for n in nodes:
        if n["kind"]=="Identita": edges.append(dict(x=0,y=0,x2=n["x"],y2=n["y"],score=0))
    axis=alt.Scale(domain=[-1.12,1.12])
    line=alt.Chart(pd.DataFrame(edges)).mark_rule(color=TEAL,opacity=.28).encode(x=alt.X("x:Q",scale=axis,axis=None),y=alt.Y("y:Q",scale=axis,axis=None),x2="x2:Q",y2="y2:Q")
    dots=alt.Chart(pd.DataFrame(nodes)).mark_circle(stroke="#b3fff0",strokeWidth=.5,opacity=.9).encode(x=alt.X("x:Q",scale=axis,axis=None),y=alt.Y("y:Q",scale=axis,axis=None),size=alt.Size("size:Q",scale=None,legend=None),color=alt.Color("kind:N",scale=alt.Scale(domain=["Identita","Správna zhoda","Chyba","Výskumné jadro"],range=[BLUE,TEAL,"#ff786c","#f1fff8"]),legend=alt.Legend(orient="bottom",title=None)),tooltip=["kind:N","label:N"])
    st.altair_chart((line+dots).properties(height=420).configure_view(stroke=None).configure(background=BG).configure_legend(labelColor="#b9d8e1"),use_container_width=True)
    st.caption("Stred = algoritmus; vnútorné uzly = označené ryby; vonkajšie uzly = testy v jednotlivých obdobiach. Veľkosť testovacieho uzla vyjadruje skóre. Poloha je schematická, nie meraná podobnosť ani neurónová sieť.")

def render():
    st.markdown('<div class="corelabel">01 / CORE TELEMETRY · VERIFIED RESEARCH</div>',unsafe_allow_html=True)
    if not REPORT.exists():
        st.info("Výskumné výsledky zatiaľ neboli publikované.")
        return
    try:
        report=json.loads(REPORT.read_text(encoding="utf-8"))
        df=pd.DataFrame(report["rows"])
        if "roi" in df:
            zone=st.radio("Výskumná zóna",sorted(df.roi.unique()),horizontal=True,key="core_zone")
            df=df[df.roi==zone]
        else:
            zone=report["roi"]
        grow=df[df.method=="Rastúca galéria"].copy()
        if grow.empty: raise ValueError("Chýbajú testovacie výsledky")
        ids=grow.fish.nunique()
        st.caption("POSLEDNÝ PUBLIKOVANÝ VÝPOČET · "+report["created"]+" · "+zone)
        a,b=st.columns(2)
        a.metric("TOP-1 / známe identity",f"{100*grow.correct.mean():.1f} %")
        b.metric("Testovacie dopyty",len(grow))
        c,d=st.columns(2)
        c.metric("Výskumné identity",ids)
        d.metric("Priemer zhôd",f"{grow.score.mean():.1f}")
        st.subheader("Identity network")
        graph(grow)
        if report.get("similarities"):
            st.subheader("Cross-identity similarity / measured")
            pairs=pd.DataFrame(report["similarities"])
            pairs=pairs[pairs.roi==zone]
            if not pairs.empty:
                nodes=sorted(set(pairs.a)|set(pairs.b))
                reverse=pairs.rename(columns={"a":"b","b":"a"})
                matrix=pd.concat([pairs,reverse],ignore_index=True)
                heat=alt.Chart(matrix).mark_rect().encode(x=alt.X("a:N",sort=nodes,title="Identita A",axis=alt.Axis(labels=False,ticks=False)),y=alt.Y("b:N",sort=nodes,title="Identita B",axis=alt.Axis(labels=False,ticks=False)),color=alt.Color("score:Q",scale=alt.Scale(scheme="viridis"),title="Overené body"),tooltip=["a:N","b:N","score:Q"]).properties(height=340)
                st.altair_chart(heat,use_container_width=True)
                st.caption("Meraná geometrická podobnosť medzi rôznymi referenčnými jedincami. Diagonála nie je vypočítaná.")
                # Metric projection of measured symmetric cross-identity scores.
                import numpy as np
                from sklearn.manifold import MDS
                sim=np.zeros((len(nodes),len(nodes)),dtype=float)
                index={node:i for i,node in enumerate(nodes)}
                for row in pairs.itertuples():
                    i,j=index[row.a],index[row.b]
                    sim[i,j]=sim[j,i]=row.score
                maximum=max(1.,float(sim.max()))
                distance=1.-sim/maximum
                np.fill_diagonal(distance,0.)
                pos=MDS(n_components=2,dissimilarity="precomputed",random_state=42,n_init=4).fit_transform(distance)
                coords=pd.DataFrame({"identity":nodes,"x":pos[:,0],"y":pos[:,1]})
                edges=[]
                for row in pairs.nlargest(min(40,len(pairs)),"score").itertuples():
                    if row.score<=0: continue
                    a,b=pos[index[row.a]],pos[index[row.b]]
                    edges.append(dict(x=a[0],y=a[1],x2=b[0],y2=b[1],score=row.score))
                points=alt.Chart(coords).mark_circle(size=125,color=TEAL,stroke="#e1fff6",strokeWidth=.7).encode(x=alt.X("x:Q",axis=None),y=alt.Y("y:Q",axis=None),tooltip=["identity:N"])
                if edges:
                    links=alt.Chart(pd.DataFrame(edges)).mark_rule(color=TEAL,opacity=.35).encode(x="x:Q",y="y:Q",x2="x2:Q",y2="y2:Q",strokeWidth=alt.StrokeWidth("score:Q",scale=alt.Scale(range=[.5,4]),legend=None),tooltip=["score:Q"])
                    points=links+points
                st.subheader("Biometric similarity space")
                st.altair_chart(points.properties(height=400).configure_view(stroke=None).configure(background=BG),use_container_width=True)
                st.caption("MDS projekcia meraných skóre medzi rôznymi rybami; vzdialenosti sú aproximáciou, hrany ukazujú najvyššie nenulové skóre. Nejde o neurónové embeddingy.")
                st.dataframe(pairs.nlargest(10,"score")[["a","b","score"]],hide_index=True)
                st.caption("Najpodobnejšie rôzne identity — kandidáti na analýzu rizika zámeny.")
        if "unknown_score" in grow:
            st.subheader("Decision intelligence")
            sample=grow[["score","unknown_score"]].rename(columns={"score":"Najlepšia zhoda","unknown_score":"Najlepšia cudzia zhoda"})
            dist=sample.melt(var_name="Typ",value_name="Body")
            hist=alt.Chart(dist).mark_bar(opacity=.65).encode(x=alt.X("Body:Q",bin=alt.Bin(maxbins=30)),y="count():Q",color=alt.Color("Typ:N",scale=alt.Scale(range=[TEAL,"#ff786c"]))).properties(height=230)
            st.altair_chart(hist,use_container_width=True)
            st.caption("Rozdelenie najlepších a cudzích zhôd v publikovanom experimente; skóre nie je pravdepodobnosť.")
        st.subheader("Scale vision / geometric evidence")
        if report.get("example") and zone=="ROI1":
            e=report["example"]
            st.image(base64.b64decode(e["image"]),caption=f"Identita {e['actual']} → {e['predicted']} · {e['verified']} geometrických spojení")
        else:
            st.caption("Pre túto zónu nie je publikovaný obrazový príklad.")
        st.subheader("Neural learning / model telemetry")
        learning_path=REPORT.parent/"learning.json"
        if learning_path.exists():
            learning=json.loads(learning_path.read_text(encoding="utf-8"))
            st.caption(learning["model"]+" · research candidate · identity-disjoint evaluation")
            a,b=st.columns(2)
            a.metric("Neural TOP-1",f"{learning['test_top1']*100:.1f} %")
            b.metric("Baseline TOP-1",f"{learning['baseline_top1']*100:.1f} %")
            c,d=st.columns(2)
            c.metric("Neural pair AUC",f"{learning['test_pair_auc']:.3f}")
            d.metric("Test identities",learning["split_counts"]["test"])
            losses=pd.DataFrame({"iteration":range(1,len(learning["loss_curve"])+1),"loss":learning["loss_curve"]})
            st.altair_chart(alt.Chart(losses).mark_line(color=TEAL,strokeWidth=2).encode(x="iteration:Q",y="loss:Q",tooltip=["iteration","loss"]).properties(height=220),use_container_width=True)
            st.caption("Tréningová strata, nie nezávislá presnosť. Model učí súhrny RootSIFT; nejde o obrazový backbone ani nasadený model.")
        else:
            st.info("Trénovací modul je pripravený. Prvý publikovaný report neurónovej siete zatiaľ chýba.")
        st.subheader("Vision neural space / image embeddings")
        vision_path=REPORT.parent/"vision.json"
        if vision_path.exists():
            import numpy as np
            from sklearn.decomposition import PCA
            vision=json.loads(vision_path.read_text(encoding="utf-8"))
            a,b=st.columns(2)
            a.metric("Vision TOP-1",f"{vision['test_top1']*100:.1f} %")
            b.metric("Test identities",vision["split_counts"]["test"])
            c,d=st.columns(2)
            c.metric("Known accepted",f"{vision['test_known_accept']*100:.1f} %")
            d.metric("Simulated unknown accepted",f"{vision['test_simulated_unknown_accept']*100:.1f} %")
            records=[r for r in vision["embeddings"] if r["roi"]==zone]
            if len(records)>=2:
                pos=PCA(n_components=2).fit_transform(np.asarray([r["embedding"] for r in records]))
                points=pd.DataFrame({"x":pos[:,0],"y":pos[:,1],"identity":[r["identity"] for r in records],"session":[r["session"] for r in records]})
                st.altair_chart(alt.Chart(points).mark_circle(size=130,opacity=.85).encode(x=alt.X("x:Q",axis=None),y=alt.Y("y:Q",axis=None),color="identity:N",tooltip=["identity","session"]).properties(height=340).configure_view(stroke=None).configure(background=BG),use_container_width=True)
                st.caption("PCA projekcia skutočných 64D embeddingov testovacích fotografií. Farba = skutočná identita, nie predikovaná skupina.")
            loss=pd.DataFrame({"epoch":range(1,len(vision["loss_curve"])+1),"loss":vision["loss_curve"]})
            st.altair_chart(alt.Chart(loss).mark_line(color=TEAL,point=True).encode(x="epoch:Q",y="loss:Q",tooltip=["epoch","loss"]).properties(height=180),use_container_width=True)
            st.caption("Výskumný kandidát, nie produkčný model. Tréning z výrezov, simulované neznáme identity.")
        else:
            st.info("Obrazový CNN tréning: výsledky zatiaľ neboli publikované.")
        st.subheader("Memory evolution")
        score=df.groupby(["session","method"],as_index=False).score.mean()
        chart=alt.Chart(score).mark_line(point=True,strokeWidth=3).encode(x=alt.X("session:O",title="Obdobie"),y=alt.Y("score:Q",title="Priemer geometrických bodov"),color=alt.Color("method:N",scale=alt.Scale(domain=["Pôvodná galéria","Rastúca galéria"],range=[BLUE,TEAL]),legend=alt.Legend(orient="bottom",title=None)),tooltip=["session","method",alt.Tooltip("score:Q",format=".1f")]).properties(height=240)
        st.altair_chart(chart,use_container_width=True)
        if report.get("zones"):
            st.subheader("Unknown rejection / validation")
            st.dataframe(pd.DataFrame(report["zones"]),hide_index=True)
        st.caption("Výskumné dáta: označené výrezy šupín, uzavretá galéria. Výsledky nie sú odhadom presnosti v teréne. RootSIFT nemá trénované neurónové váhy.")
        st.markdown("[Zdroj dát · Zenodo CC BY 4.0](https://zenodo.org/records/7654255) · [Výpočet a logy](https://github.com/Slovakiana/supina/actions/runs/"+str(int(report["run_id"]))+")")
    except Exception as e:
        st.error("Výskumný report nie je dostupný: "+str(e))
