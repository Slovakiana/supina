"""Private, bounded, in-session live comparison of two manually aligned scale ROIs."""
import io,time,hashlib,os,threading
_AUTO_LOCK=threading.Lock()
from social_card import card
from pathlib import Path
import cv2
import numpy as np
from PIL import Image,ImageOps
import streamlit as st
from supina_brain import features as F
from supina_brain.model_registry import load_metric,pair_score

def prepare(raw, box=None, mirror=False, automatic=False):
    if len(raw)>10*1024*1024: raise ValueError("Maximum 10 MiB per photo.")
    with Image.open(io.BytesIO(raw)) as im:
        if im.width*im.height>16_000_000 or min(im.size)<64: raise ValueError("Use a detailed crop between 64 px and 16 MP.")
        im=ImageOps.exif_transpose(im)
        if automatic:
            from supina_brain.segment import cut
            rgb=np.asarray(im.convert("RGB"))
            with _AUTO_LOCK:
                result=cut(cv2.cvtColor(rgb,cv2.COLOR_RGB2BGR))
                if result.uncertain: raise ValueError("Uncertain fish orientation. Switch to assisted selection.")
                gray,mask=F.prepare(result.image,result.mask,frame=True)
                feat=F.extract(gray,mask)
            return np.where(mask>0,gray,0).astype(np.uint8),feat
        im=im.convert("L")
        if box is not None:
            w,h=im.size
            x0,y0,x1,y1=box
            im=im.crop((round(w*x0/100),round(h*y0/100),round(w*x1/100),round(h*y1/100)))
        if min(im.size)<64: raise ValueError("Selected crop is too small; use a larger area.")
        if mirror: im=ImageOps.mirror(im)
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
    modes=["Scale crops","Assisted full photos"]
    if os.environ.get("BRAIN_AUTO_SEGMENT")=="1": modes.append("Automatic full photos")
    mode=st.radio("Photo preparation",modes,key="live_preparation")
    field=mode=="Assisted full photos"
    automatic=mode=="Automatic full photos"
    if automatic: st.caption("One fish per photo; same anatomical side. Experimental detector and mask; manual review required.")
    boxes=[None,None]; mirrors=[False,False]
    if field:
        st.caption("Select one fish per image. Keep the same anatomical side and region; exclude hands, background, text and fins.")
        for i,file in enumerate((left,right)):
            if not file: continue
            with Image.open(io.BytesIO(file.getvalue())) as src:
                if src.width*src.height>16_000_000: continue
                preview=ImageOps.exif_transpose(src).convert("RGB")
                preview.thumbnail((700,700))
            x0,x1=st.slider(f"Photo {i+1} / horizontal region (%)",0,100,(20,80),key=f"field_x_{i}")
            y0,y1=st.slider(f"Photo {i+1} / vertical region (%)",0,100,(35,70),key=f"field_y_{i}")
            boxes[i]=(x0,y0,x1,y1)
            mirrors[i]=st.checkbox(f"Photo {i+1} / reverse image orientation",key=f"field_flip_{i}")
            from PIL import ImageDraw
            draw=ImageDraw.Draw(preview)
            w,h=preview.size
            draw.rectangle((w*x0/100,h*y0/100,w*x1/100,h*y1/100),outline="#58ead3",width=3)
            st.image(preview,caption="Selected region; manual guidance, not automatic segmentation.")
    signature=(tuple(hashlib.sha256(f.getvalue()).hexdigest() if f else None for f in (left,right)),tuple(boxes),tuple(mirrors),mode)
    if st.session_state.get("live_scan_signature")!=signature:
        st.session_state.pop("live_scan_result",None)
    if st.button("Run biometric scan",disabled=not(left and right),key="live_run"):
        st.session_state.pop("live_scan_result",None)
        try:
            t=time.perf_counter()
            with st.spinner("Extracting local features and checking geometric correspondence"):
                g,fa=prepare(left.getvalue(),boxes[0],mirrors[0],automatic); h,fb=prepare(right.getvalue(),boxes[1],mirrors[1],automatic)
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
