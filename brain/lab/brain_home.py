"""Minimal mobile-first public brain overview. No private data or simulated telemetry."""
import math,base64,io
import streamlit as st
from PIL import Image
from presentation import read
from social_card import card

def brain_svg():
    # Deliberately schematic functional network, not trained neuron topology.
    nodes=[(180,46),(130,59),(230,59),(87,97),(273,97),(115,137),(245,137),(180,104),(69,155),(291,155),(102,204),(258,204),(151,185),(209,185),(180,232)]
    edges=[]
    for i,(x,y) in enumerate(nodes):
        for j,(u,v) in enumerate(nodes[:i]):
            if math.hypot(x-u,y-v)<85:
                edges.append(f'<path d="M{x} {y} L{u} {v}" stroke="#54ddc8" stroke-opacity=".38" stroke-width="1.2"/>')
    dots=[f'<circle cx="{x}" cy="{y}" r="11" fill="#55dfc8" opacity=".09"/><circle cx="{x}" cy="{y}" r="3.5" fill="#91ffe8"/>' for x,y in nodes]
    return '<svg viewBox="0 0 360 270" role="img" aria-label="Schematicka funkcna siet mozgu" style="width:100%;max-width:480px;display:block;margin:auto"><defs><radialGradient id="glow"><stop stop-color="#1b665e" stop-opacity=".5"/><stop offset="1" stop-color="#081820" stop-opacity="0"/></radialGradient></defs><ellipse cx="180" cy="135" rx="170" ry="130" fill="url(#glow)"/><path d="M180 36 C140 16 84 45 76 81 C37 100 35 158 70 179 C65 223 122 248 180 234 C238 248 295 223 290 179 C325 158 323 100 284 81 C276 45 220 16 180 36Z" fill="none" stroke="#34786f" stroke-width="1.4"/>'+''.join(edges+dots)+'<circle cx="180" cy="104" r="13" fill="#58ead3" opacity=".22"/><circle cx="180" cy="104" r="6" fill="#eafff8"/></svg>'

def home():
    report=read("latest.json")
    st.markdown('<div style="text-align:center"><div style="color:#58ead3;letter-spacing:3px;font-size:12px">ŠUPINA / IDENTITY INTELLIGENCE</div><h1 style="font-size:clamp(28px,6vw,48px);margin:8px 0">AI BRAIN</h1><p style="color:#b4d2d7">Každá ryba má svoj podpis.</p>'+brain_svg()+'</div>',unsafe_allow_html=True)
    st.caption("Schematická mapa funkcií mozgu · nie živá aktivita neurónov")
    if report:
        rows=[r for r in report["rows"] if r["method"]=="Rastúca galéria"]
        a,b=st.columns(2)
        a.metric("Výskumné identity",report["identities"])
        b.metric("Pozorovania",report["photos"])
        c,d=st.columns(2)
        c.metric("Geometrická TOP-1",f"{100*sum(r['correct'] for r in rows)/len(rows):.1f}%" if rows else "—")
        d.metric("Naučené modely",sum(bool(read(n)) for n in ("learning.json","vision.json","vision-v2.json")))
        st.caption("Verejný výskum · označené výrezy · nie presnosť v teréne")
    st.markdown("#### Ako mozog pracuje")
    st.markdown("**Vidí → vytvorí odtlačok → porovná pamäť → navrhne identitu**")
    st.caption("Think: vyskúšaj porovnanie. Lab: všetky výsledky a pokročilé nástroje.")

def replay():
    report=read("latest.json")
    st.subheader("Ako mozog porovnáva šupiny")
    st.caption("Zaznamenaný výskumný príklad, nie živý výpočet.")
    e=report.get("example")
    if not e:
        st.info("Ukážka zatiaľ nie je dostupná.");return
    raw=base64.b64decode(e["image"])
    st.image(raw)
    a,b=st.columns(2);a.metric("Overené spojenia",e["verified"]);b.metric("Predikovaná identita",str(e["predicted"]))
    st.caption("Skóre nie je pravdepodobnosť. Identitu treba overiť.")
    st.download_button("Prezentačný obrázok",card(Image.open(io.BytesIO(raw)),e["verified"],"Recorded scale comparison","Public dataset / Zenodo 7654255 / CC BY 4.0"),"supina-research.png","image/png",key="simple_poster")
