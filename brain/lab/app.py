"""Independent local-first fish identity lab. Run with Streamlit."""
import hashlib
import io
import os
import sqlite3
import sys
import tempfile
import uuid
from pathlib import Path

import cv2
import numpy as np
from PIL import Image, ImageOps
import streamlit as st
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from supina_brain import features as F
from supina_brain.verify import inliers

st.set_page_config(page_title="Šupina Brain Lab", page_icon="🐟", layout="wide")
# Community Cloud: require a configured password before accessing any data.
import hmac
try:
    password = st.secrets.get("LAB_PASSWORD", "")
except (FileNotFoundError, st.errors.StreamlitSecretNotFoundError):
    password = os.environ.get("LAB_PASSWORD", "")
if not password:
    st.warning("Brain Lab je uzamknutý. Nastav LAB_PASSWORD v Streamlit Secrets.")
    st.stop()
if not st.session_state.get("authenticated", False):
    entered = st.text_input("Prístupové heslo", type="password")
    if st.button("Prihlásiť"):
        if hmac.compare_digest(entered.encode(), str(password).encode()):
            st.session_state["authenticated"] = True
            st.rerun()
        else:
            st.error("Nesprávne heslo")
    st.stop()
ROOT = Path(os.environ.get("LAB_DATA", "./lab-data"))
ROOT.mkdir(parents=True, exist_ok=True)
DB = ROOT / "lab.sqlite3"
MAX_BYTES = 15 * 1024 * 1024
Image.MAX_IMAGE_PIXELS = 25_000_000

def connect():
    db = sqlite3.connect(DB, timeout=30)
    db.row_factory = sqlite3.Row
    db.execute("PRAGMA foreign_keys=ON")
    db.execute("PRAGMA journal_mode=WAL")
    return db

with connect() as db:
    db.executescript("""
    CREATE TABLE IF NOT EXISTS fish(id TEXT PRIMARY KEY, name TEXT NOT NULL, species TEXT NOT NULL);
    CREATE TABLE IF NOT EXISTS photos(id TEXT PRIMARY KEY, sha TEXT UNIQUE NOT NULL,
      image BLOB NOT NULL, side TEXT NOT NULL, species TEXT NOT NULL, mode TEXT NOT NULL,
      fish_id TEXT REFERENCES fish(id), created TEXT DEFAULT CURRENT_TIMESTAMP);
    CREATE TABLE IF NOT EXISTS prints(photo_id TEXT REFERENCES photos(id), variant INTEGER,
      xy BLOB NOT NULL, des BLOB NOT NULL, PRIMARY KEY(photo_id,variant));
    CREATE TABLE IF NOT EXISTS feedback(id INTEGER PRIMARY KEY, photo_id TEXT REFERENCES photos(id),
      candidate_id TEXT REFERENCES fish(id), score INTEGER, selected_id TEXT REFERENCES fish(id),
      created TEXT DEFAULT CURRENT_TIMESTAMP);
    """)

def pack(a):
    f = io.BytesIO()
    np.save(f, a, allow_pickle=False)
    return f.getvalue()

def unpack(b):
    return np.load(io.BytesIO(b), allow_pickle=False)

def process(raw, mode, head):
    if len(raw) > MAX_BYTES:
        raise ValueError("Maximum 15 MB")
    with Image.open(io.BytesIO(raw)) as im:
        if im.width * im.height > 25_000_000:
            raise ValueError("Maximum 25 MP")
        im = ImageOps.exif_transpose(im).convert("RGB")
        im.thumbnail((2400,2400))
        out = io.BytesIO()
        im.save(out, format="JPEG", quality=94)
        data = out.getvalue()
    with tempfile.NamedTemporaryFile(suffix=".jpg") as tmp:
        tmp.write(data)
        tmp.flush()
        if mode == "automatic":
            feats = F.from_photo(tmp.name, head_right=head)
        else:
            feats = [F.from_path(tmp.name, frame=False, mirror=head is False)]
    if not feats or max(map(len, feats)) < 8:
        raise ValueError("Nedostatok detailov šupín; skús ostrejšiu fotku.")
    return data, feats

def ingest(raw, species, side, mode, head):
    sha = hashlib.sha256(raw).hexdigest()
    with connect() as db:
        existing = db.execute("SELECT id FROM photos WHERE sha=?", (sha,)).fetchone()
        if existing:
            return False
    data, feats = process(raw, mode, head)
    pid = uuid.uuid4().hex
    with connect() as db:
        cur = db.execute("INSERT OR IGNORE INTO photos(id,sha,image,side,species,mode) VALUES(?,?,?,?,?,?)",
                         (pid,sha,data,side,species,mode))
        if not cur.rowcount:
            return False
        for i, f in enumerate(feats):
            db.execute("INSERT INTO prints VALUES(?,?,?,?)",(pid,i,pack(f.xy),pack(f.des)))
    return True

def rank(photo):
    with connect() as db:
        q = db.execute("SELECT xy,des FROM prints WHERE photo_id=?", (photo["id"],)).fetchall()
        rows = db.execute("""SELECT p.id,p.fish_id,f.name,t.xy,t.des
          FROM photos p JOIN prints t ON t.photo_id=p.id JOIN fish f ON f.id=p.fish_id
          WHERE p.species=? AND p.side=? AND p.mode=? AND p.id<>?""",
          (photo["species"],photo["side"],photo["mode"],photo["id"])).fetchall()
    query = [F.Features(unpack(x["xy"]),unpack(x["des"])) for x in q]
    best = {}
    for row in rows:
        other = F.Features(unpack(row["xy"]),unpack(row["des"]))
        score = max(inliers(x,other) for x in query)
        fid = row["fish_id"]
        if fid not in best or score > best[fid]["score"]:
            best[fid] = dict(fish_id=fid,name=row["name"],photo_id=row["id"],score=score)
    return sorted(best.values(), key=lambda x:(-x["score"],x["fish_id"]))[:5]

def confirm(photo, candidates, existing=None, name=None):
    with connect() as db:
        db.execute("BEGIN IMMEDIATE")
        row = db.execute("SELECT fish_id FROM photos WHERE id=?", (photo["id"],)).fetchone()
        if not row or row["fish_id"]:
            raise ValueError("Fotka už bola spracovaná.")
        if existing:
            if not db.execute("SELECT id FROM fish WHERE id=? AND species=?",
                              (existing,photo["species"])).fetchone():
                raise ValueError("Neplatná identita.")
            fid = existing
        else:
            fid = uuid.uuid4().hex
            db.execute("INSERT INTO fish VALUES(?,?,?)",(fid,name.strip(),photo["species"]))
        db.execute("UPDATE photos SET fish_id=? WHERE id=?",(fid,photo["id"]))
        for c in candidates or [dict(fish_id=None,score=None)]:
            db.execute("INSERT INTO feedback(photo_id,candidate_id,score,selected_id) VALUES(?,?,?,?)",
                       (photo["id"],c["fish_id"],c["score"],fid))

st.title("Šupina Brain Lab")
st.warning("Experimentálny Cloud Lite: lokálne dáta sa môžu pri reštarte stratiť. Používaj iba testovacie fotografie a exportuj zálohy.")
st.caption("Experimentálny identifikačný systém · skóre = geometricky overené body, nie percento istoty.")
with connect() as db:
    n,p,u = [db.execute(s).fetchone()[0] for s in (
        "SELECT count(*) FROM fish","SELECT count(*) FROM photos",
        "SELECT count(*) FROM photos WHERE fish_id IS NULL")]
a,b,c = st.columns(3)
a.metric("Jedince",n); b.metric("Fotografie",p); c.metric("Na overenie",u)
upload,review,export = st.tabs(["Import","Overenie identity","Export"])
with upload:
    species = st.selectbox("Druh",["kapor","amur","jeseter","iný"])
    side = st.selectbox("Anatomický bok ryby",["left","right"],format_func=lambda x:{"left":"ľavý","right":"pravý"}[x])
    mode = "roi"
    st.info("Cloud Lite: nahraj ručne vyrezanú zónu šupín. Automatická segmentácia je zatiaľ vypnutá.")
    head = st.selectbox("Smer hlavy na fotografii",["unknown","right","left"])
    files = st.file_uploader("Fotografie rovnakého druhu, boku a orientácie",type=["jpg","jpeg","png"],accept_multiple_files=True)
    if st.button("Spracovať import",disabled=not files):
        for file in files:
            try:
                ok = ingest(file.getvalue(),species,side,mode,{"unknown":None,"right":True,"left":False}[head])
                st.write(file.name, "✓ uložená" if ok else "– duplicita")
            except Exception as e:
                st.error(f"{file.name}: {e}")
        st.rerun()
with review:
    with connect() as db:
        pending = db.execute("SELECT id,species,side FROM photos WHERE fish_id IS NULL ORDER BY created,id").fetchall()
    if not pending:
        st.info("Nie sú žiadne neoverené fotografie.")
    else:
        pid = st.selectbox("Fotografia", [x["id"] for x in pending],
            format_func=lambda x: next(f'{p["species"]} · {p["side"]} · {x[:8]}' for p in pending if p["id"]==x))
        with connect() as db:
            photo = db.execute("SELECT * FROM photos WHERE id=?",(pid,)).fetchone()
            identities = db.execute("SELECT id,name FROM fish WHERE species=? ORDER BY name,id",(photo["species"],)).fetchall()
        st.image(photo["image"],caption="Nová fotografia",width=480)
        candidates = rank(photo)
        if candidates:
            cols = st.columns(len(candidates))
            for col,cand in zip(cols,candidates):
                with connect() as db:
                    img = db.execute("SELECT image FROM photos WHERE id=?",(cand["photo_id"],)).fetchone()[0]
                col.image(img)
                col.write(cand["name"],str(cand["score"])+" bodov")
        else:
            st.info("Žiadne porovnateľné potvrdené fotografie. Neznamená to automaticky novú rybu.")
        choices = {x["id"]: f'{x["name"]} ({x["id"][:8]})' for x in identities}
        selection = st.selectbox("Rozhodnutie",["skip","new"]+list(choices),
            format_func=lambda x:{"skip":"Neisté – ponechať bez potvrdenia","new":"Nový jedinec"}.get(x,choices.get(x,x)),key="select_"+pid)
        name = st.text_input("Meno novej ryby",key="name_"+pid) if selection=="new" else ""
        if st.button("Potvrdiť identitu",disabled=selection=="skip" or (selection=="new" and not name.strip())):
            confirm(photo,candidates,existing=None if selection=="new" else selection,name=name)
            st.rerun()
with export:
    st.info("Export databázy obsahuje fotografie aj potvrdené identity. Uchovávaj ho súkromne.")
    if st.button("Pripraviť konzistentnú zálohu"):
        with tempfile.TemporaryDirectory() as td:
            dest = Path(td)/"snapshot.sqlite3"
            with connect() as src, sqlite3.connect(dest) as target:
                src.backup(target)
            st.session_state["backup"] = dest.read_bytes()
    if "backup" in st.session_state:
        st.download_button("Stiahnuť zálohu",st.session_state["backup"],"supina-lab.sqlite3","application/octet-stream")
