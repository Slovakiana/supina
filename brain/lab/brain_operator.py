"""Run only on localhost. No cloud auth, no public photo uploads."""
import os,json
from pathlib import Path
import streamlit as st
from brain_runtime import Brain
st.set_page_config(page_title="Šupina Brain Operator",page_icon="🧠",layout="wide")
st.title("ŠUPINA BRAIN // OPERATOR")
st.caption("Lokálny výskumný režim · ručne zarovnané ROI kapra · žiadne automatické priradenie identity")
weights=os.environ.get("BRAIN_WEIGHTS","encoder")
database=os.environ.get("BRAIN_DB","brain-state/brain.sqlite")
@st.cache_resource
def boot(weights,database):return Brain(weights,database)
try:brain=boot(weights,database)
except Exception as exc:
    st.error(f"Mozog nie je pripravený: {type(exc).__name__}. Skontroluj lokálne váhy BRAIN_WEIGHTS.")
    st.stop()
with st.expander("Prijať podnet",expanded=True):
    with st.form("observe"):
        event=st.text_input("Identifikátor úlovku")
        side=st.selectbox("Anatomický bok",["left","right"])
        region=st.selectbox("Zarovnaná oblasť",["ROI1","ROI2"])
        photo=st.file_uploader("Výrez šupín",type=["jpg","jpeg","png","webp"])
        submitted=st.form_submit_button("Analyzovať",disabled=False)
    if submitted:
        if photo is None:st.warning("Vyber výrez.")
        else:
            try:st.session_state["latest_result"]=brain.observe(event,side,region,photo.getvalue())
            except Exception as exc:st.error(f"Podnet neprijatý: {type(exc).__name__}")
    if "latest_result" in st.session_state:st.json(st.session_state["latest_result"])
with st.expander("Potvrdená skúsenosť"):
    st.caption("Iba nezávisle overená identita; návrh mozgu sám o sebe nie je dôkaz.")
    with st.form("confirm"):
        ev=st.text_input("Identifikátor úlovku",key="feedback_event")
        identity=st.text_input("Overená identita")
        evidence=st.text_input("Referencia nezávislého overenia")
        ok=st.form_submit_button("Uložiť potvrdenú skúsenosť")
    if ok:
        try:st.json(brain.confirm(ev,identity,evidence))
        except Exception as exc:st.error(f"Potvrdenie neprijaté: {type(exc).__name__}")
@st.fragment(run_every=2)
def journal():
    st.caption("Skutočná lokálna pamäť a stav")
    st.json(brain.status())
    with brain.connect() as db:
        exists=db.execute("SELECT 1 FROM sqlite_master WHERE type='table' AND name='learning_jobs'").fetchone()
        if exists:
            jobs=db.execute("SELECT manifest,state FROM learning_jobs ORDER BY rowid DESC LIMIT 10").fetchall()
            st.caption("Učenie: "+", ".join(f"{sha[:10]} {state}" for sha,state in jobs))
    lines=[f"{e['time']} | {e['kind']} | {json.dumps(e['detail'],ensure_ascii=False)}" for e in brain.events()]
    st.code("\n".join(lines) or "[IDLE] Zatiaľ bez udalostí",language="text",wrap_lines=True)
journal()
