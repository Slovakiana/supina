"""Bounded research benchmark; never mixes public dataset with private gallery."""
import io
import re
import tempfile
import zipfile
from pathlib import PurePosixPath
import urllib.request
import json
import cv2
import numpy as np
import pandas as pd
import streamlit as st
from supina_brain import features as F
from supina_brain.verify import inliers

RECORDS = (7654255,7214419)
LIMIT = 80 * 1024 * 1024
DISK_LIMIT = 1024 * 1024 * 1024

@st.cache_data(ttl=3600,show_spinner=False)
def archives(record):
    with urllib.request.urlopen(f"https://zenodo.org/api/records/{record}",timeout=20) as response:
        meta=json.load(response)
    license=meta.get("metadata",{}).get("license",{})
    files=[f for f in meta.get("files",[]) if f["key"].lower().endswith(".zip")]
    return license,[(f["key"],f["size"],f["links"].get("content",f["links"]["self"])) for f in files]

def download_disk(url,size):
    from urllib.parse import urlparse
    p=urlparse(url)
    if p.scheme!="https" or p.hostname!="zenodo.org" or size>DISK_LIMIT:
        raise ValueError("Nepovolený zdroj alebo archív nad 1 GiB.")
    f=tempfile.TemporaryFile()
    try:
        with urllib.request.urlopen(url,timeout=60) as response:
            total=0
            while True:
                block=response.read(1024*1024)
                if not block: break
                total+=len(block)
                if total>DISK_LIMIT: raise ValueError("Prekročený limit disku.")
                f.write(block)
        f.seek(0)
        return f
    except Exception:
        f.close()
        raise

def download(url,size):
    from urllib.parse import urlparse
    p=urlparse(url)
    if p.scheme!="https" or p.hostname!="zenodo.org" or size>LIMIT:
        raise ValueError("Archív prekračuje limit alebo nemá povolený zdroj.")
    with urllib.request.urlopen(url,timeout=60) as response:
        data=response.read(LIMIT+1)
    if len(data)>LIMIT:
        raise ValueError("Archív prekračuje limit 80 MiB.")
    return data

def evaluate(raw,roi,n,progress, memory_sink=None):
    data={}
    with zipfile.ZipFile(io.BytesIO(raw) if isinstance(raw,bytes) else raw) as z:
        for item in sorted(z.infolist(),key=lambda x:x.filename):
            parts=PurePosixPath(item.filename.replace("\\","/")).parts
            if len(parts)<4 or item.file_size>8*1024*1024 or item.is_dir():
                continue
            if parts[-4] not in ("01","02","03","04") or parts[-3].upper()!=roi:
                continue
            if not parts[-1].lower().endswith((".jpg",".jpeg",".png",".bmp")):
                continue
            fid=re.sub(r"^roi(fish)?","",parts[-2],flags=re.I)
            data.setdefault(parts[-4],{}).setdefault(fid,item)
        if "01" not in data or len(data)<2:
            raise ValueError("Tento archív neobsahuje požadované označené ROI z viacerých sedení. Vyber archív kaprov alebo inú zónu. Rozpoznané sedenia: "+str(sorted(data)))
        ids=sorted(set(data["01"]).intersection(*(set(d) for d in data.values())))[:n]
        if len(ids)<2:
            raise ValueError("Menej ako dve spoločné identity.")
        samples={}
        for session,group in sorted(data.items()):
            for fid in ids:
                raw_image=z.read(group[fid])
                img=cv2.imdecode(np.frombuffer(raw_image,np.uint8),cv2.IMREAD_GRAYSCALE)
                if img is None or img.size>16_000_000:
                    raise ValueError("Neplatný alebo príliš veľký obrázok.")
                gray=F.prepare(img,frame=False)[0]
                feat=F.extract(gray)
                if len(feat)<8:
                    raise ValueError("Nedostatok lokálnych bodov v datasete.")
                samples[session,fid]=(gray,feat)
    if memory_sink is not None:
        memory_sink(roi,samples)
    base=[("01",fid) for fid in ids]
    memory=list(base)
    rows=[]
    example=None
    sessions=sorted(data)
    for i,session in enumerate(sessions[1:]):
        for j,fid in enumerate(ids):
            gray,q=samples[session,fid]
            scores={key:inliers(q,samples[key][1]) for key in memory}
            for label,gallery in [("Pôvodná galéria",base),("Rastúca galéria",memory)]:
                best=max(gallery,key=lambda key:scores[key])
                impostor=max((scores[key] for key in gallery if key[1]!=fid),default=0)
                rows.append(dict(session=session,fish=fid,method=label,correct=int(best[1]==fid and scores[best]>0),score=scores[best],predicted=best[1],unknown_score=impostor))
                if label=="Rastúca galéria" and example is None:
                    example=(gray,q,*samples[best],fid,best[1])
            progress.progress((i*len(ids)+j+1)/((len(sessions)-1)*len(ids)))
        memory.extend((session,fid) for fid in ids)
    return pd.DataFrame(rows),example,len(samples),len(ids)

def render(fingerprint_gray, match_view):
    st.subheader("Research datasets / Common carp")
    st.caption("Bartunek & Císař · Zenodo · oddelený benchmark na označených výrezoch šupín.")
    st.markdown("[Zdroj datasetu](https://doi.org/10.5281/zenodo.7654255) · [Publikácia](https://pmc.ncbi.nlm.nih.gov/articles/PMC10293972/)")
    st.subheader("Compute Engine / nezávislé výpočty")
    st.markdown("[Otvoriť výpočty a logy na GitHube](https://github.com/Slovakiana/supina/actions)")
    from pathlib import Path
    report_path=Path(__file__).parent/"results"/"latest.json"
    if report_path.exists():
        try:
            import base64
            report=json.loads(report_path.read_text(encoding="utf-8"))
            df=pd.DataFrame(report["rows"])
            st.caption("Posledný uložený experiment · "+report["created"]+" · CC BY 4.0 · [Zenodo](https://zenodo.org/records/7654255)")
            a,b,c=st.columns(3)
            a.metric("Jedince",report["identities"])
            b.metric("Fotografie",report["photos"])
            c.metric("Testovacie dopyty",len(df)//2)
            st.line_chart(df.groupby(["session","method"]).correct.mean().unstack()*100)
            if report.get("zones"):
                st.subheader("Validation / známe a neznáme identity")
                st.caption("Simulovaná neznáma identita: z galérie sú vylúčené všetky jej referencie. Prah je zvolený na sedení 02, vyhodnotený na neskorších sedeniach; nejde o nezávislé nové ryby.")
                st.dataframe(pd.DataFrame(report["zones"]),hide_index=True)
                st.caption("Výskumná pamäť: "+str(report.get("memory_samples",0))+" uložených odtlačkov · artefakt výpočtu (30 dní).")
                st.markdown("[Artefakty a kompletné logy](https://github.com/Slovakiana/supina/actions/runs/"+str(report["run_id"])+")")
            if report.get("example"):
                e=report["example"]
                st.image(base64.b64decode(e["image"]),caption=f"Identita {e['actual']} · predikcia {e['predicted']} · {e['verified']} spojení")
            st.download_button("Stiahnuť výsledky výpočtového mozgu",df.to_csv(index=False),"batch-results.csv","text/csv")
        except Exception as e:
            st.error("Report sa nepodarilo načítať: "+str(e))
    else:
        st.info("Zatiaľ nie je publikovaný dokončený dávkový experiment.")
    with st.expander("Manuálny experiment (viazaný na webovú reláciu)"):
        render_manual(fingerprint_gray,match_view)

def render_manual(fingerprint_gray,match_view):
    record=st.selectbox("Zenodo záznam",RECORDS)
    if st.button("Načítať dostupné archívy"):
        try:
            st.session_state["research_archives"]=(record,*archives(record))
        except Exception as e:
            st.error(f"Zenodo sa nepodarilo načítať: {e}")
    state=st.session_state.get("research_archives")
    if state and state[0]==record:
        _,license,files=state
        st.write("Licencia podľa Zenodo:",license)
        eligible=sorted([f for f in files if f[1]<=DISK_LIMIT], key=lambda f:(not bool(re.search(r"carp|kapr",f[0],re.I)),not bool(re.search(r"roi",f[0],re.I)),f[0]))
        st.dataframe(pd.DataFrame([{"Archív":f[0],"MiB":round(f[1]/1048576,1)} for f in files]),hide_index=True)
        if not eligible:
            st.warning("Žiadny ZIP do 1 GiB. Zoznam nižšie ukazuje dostupné súbory.")
        else:
            f=st.selectbox("Archív",eligible,format_func=lambda x:f"{x[0]} · {x[1]/1048576:.1f} MiB")
            if st.button("Vybrať vedecké dáta"):
                try:
                    st.session_state["research_selection"]=f
                    st.session_state.pop("research_data",None)
                    st.session_state["research_source"]=f"Zenodo {record}: {f[0]}"
                    st.session_state.pop("research_result",None)
                except Exception as e:
                    st.error(str(e))
    upload=st.file_uploader("Alternatívne: ZIP s označenými ROI výrezmi",type="zip",key="research_zip")
    raw_preview=upload.getvalue() if upload else st.session_state.get("research_data")
    if st.session_state.get("research_selection"):
        st.caption("Vybraný archív: "+st.session_state["research_selection"][0]+" · stiahne sa na dočasný disk pri spustení testu.")
    if raw_preview:
        st.caption("Načítaný archív: "+("vlastný ZIP" if upload else st.session_state.get("research_source","?")))
        try:
            with zipfile.ZipFile(io.BytesIO(raw_preview)) as z:
                names=[i.filename for i in z.infolist() if not i.is_dir()]
                with st.expander("Diagnostika archívu – názvy súborov"):
                    st.code("\n".join(names[:35]))
                st.caption(f"Súbory v archíve: {len(names)}")
        except zipfile.BadZipFile:
            st.error("Stiahnutý súbor nie je platný ZIP.")
    roi=st.selectbox("Zóna šupín",["ROI1","ROI2"])
    n=st.slider("Maximum jedincov (CPU test)",2,16,6)
    if st.button("Spustiť chronologický benchmark",disabled=not (upload or st.session_state.get("research_selection"))):
        try:
            with st.spinner("Sťahovanie na disk a výpočet skutočných odtlačkov"):
                if upload:
                    raw=upload.getvalue()
                    if len(raw)>LIMIT: raise ValueError("Maximum 80 MiB pre ručný upload.")
                    result=evaluate(raw,roi,n,st.progress(0.0))
                else:
                    selected=st.session_state["research_selection"]
                    with download_disk(selected[2],selected[1]) as raw:
                        result=evaluate(raw,roi,n,st.progress(0.0))
            st.session_state["research_result"]=(*result,roi,"Vlastný ZIP" if upload else st.session_state["research_source"])
        except Exception as e:
            st.error(str(e))
    result=st.session_state.get("research_result")
    if result:
        df,example,total,ids,zone,source=result
        st.caption(f"{source} · {zone} · jedna fotka na jedinca a sedenie")
        a,b,c=st.columns(3)
        a.metric("Jedince",ids)
        b.metric("Fotografie",total)
        c.metric("Testovacie dopyty",len(df)//2)
        chart=df.groupby(["session","method"]).correct.mean().unstack()*100
        st.line_chart(chart)
        st.dataframe(chart, use_container_width=True)
        if example:
            g,q,h,t,fid,pred=example
            image,count=match_view(fingerprint_gray(g,q),fingerprint_gray(h,t),q,t)
            st.image(image,caption=f"Skutočná identita {fid} · predikcia {pred} · {count} geometrických spojení")
        st.download_button("Export výsledkov CSV",df.to_csv(index=False),"research.csv","text/csv")
        st.caption("Uzavretá množina známych jedincov. Nové identity ani terénne fotografie sa tu netestujú. Galéria sa rozširuje až po vyhodnotení celého sedenia so známymi štítkami. Nejde o tréning neurónovej siete.")
