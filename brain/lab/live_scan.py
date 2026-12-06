"""Private, bounded, in-session live comparison of two manually aligned scale ROIs."""
import io,time,hashlib
from social_card import card
from pathlib import Path
import cv2
import numpy as np
from PIL import Image,ImageOps
import streamlit as st
from supina_brain import features as F
from supina_brain.model_registry import load_metric,pair_score

def prepare(raw):
    if len(raw)>10*1024*1024: raise ValueError("Maximum 10 MiB per photo.")
    with Image.open(io.BytesIO(raw)) as im:
        if im.width*im.height>16_000_000 or min(im.size)<64: raise ValueError("Use a detailed crop between 64 px and 16 MP.")
        im=ImageOps.exif_transpose(im).convert("L")
        if max(im.size)/min(im.size)>4: raise ValueError("Use a crop with aspect ratio no greater than 4:1.")
        im.thumbnail((1800,1800))
        gray=F.prepare(np.asarray(im),frame=False)[0]
    return gray,F.extract(gray)

def render(fingerprint_gray,match_view):
    st.markdown("## LIVE THINKING / BIOMETRIC SCAN")
    st.caption("Actual CPU inference · two aligned crops of the same anatomical region and side · no permanent gallery import.")
    a,b=st.columns(2)
    left=a.file_uploader("Reference crop",type=["jpg","jpeg","png"],key="live_reference")
    right=b.file_uploader("Query crop",type=["jpg","jpeg","png"],key="live_query")
    signature=tuple(hashlib.sha256(f.getvalue()).hexdigest() if f else None for f in (left,right))
    if st.session_state.get("live_scan_signature")!=signature:
        st.session_state.pop("live_scan_result",None)
    if st.button("Run biometric scan",disabled=not(left and right),key="live_run"):
        st.session_state.pop("live_scan_result",None)
        try:
            t=time.perf_counter()
            with st.spinner("Extracting local features and checking geometric correspondence"):
                g,fa=prepare(left.getvalue()); h,fb=prepare(right.getvalue())
                if min(len(fa),len(fb))<8: raise ValueError("Insufficient local features. Try sharper scale crops.")
                x,y=fingerprint_gray(g,fa),fingerprint_gray(h,fb)
                image,count=match_view(x,y,fa,fb)
                modelpath=Path(__file__).parent/"results"/"learned-weights.npz"
                neural=None
                if modelpath.exists():
                    neural=pair_score(fa.des,fb.des,load_metric(modelpath))
                st.session_state["live_scan_signature"]=signature
                st.session_state["live_scan_result"]=(x,y,image,len(fa),len(fb),count,neural,(time.perf_counter()-t)*1000)
        except Exception as e:
            st.error(str(e))
    result=st.session_state.get("live_scan_result")
    if result:
        x,y,image,n,m,count,neural,ms=result
        a,b=st.columns(2);a.image(x,caption=f"Reference · {n} local points");b.image(y,caption=f"Query · {m} local points")
        st.markdown("### Geometric evidence")
        st.image(image,caption=f"{count} RANSAC-verified connections in this computation")
        a,b=st.columns(2);a.metric("Verified connections",count);b.metric("Compute time",f"{ms:.0f} ms")
        if neural is not None:
            st.metric("Research MLP pair score",f"{neural:.4f}")
            st.caption("Neural score is not a calibrated probability. It does not override geometry.")
        st.warning("Manual review required. Pair comparison is not a gallery identification; no validated field-photo threshold.")
        if st.checkbox("Include these private crops in a shareable image",key="live_share_consent"):
            poster=card(Image.fromarray(image),count,"Live scale comparison","Manual review required / research pair scan",neural)
            st.download_button("Download private scan card",poster,"supina-live-scan.png","image/png",key="live_poster")
        if st.button("Clear scan",key="live_clear"):
            st.session_state.pop("live_scan_result",None);st.rerun()
