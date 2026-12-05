"""Služba mozgu Šupiny (HTTP API pre appku).

Appka pošle fotku nového úlovku, revír, druh a bok ryby. Služba:

1. overí prihláseného rybára (jeho Supabase token),
2. načíta galériu: všetky úlovky s fotkou toho istého druhu a boku
   v revíri (s tokenom rybára, platí Row Level Security),
3. odtlačky galérie počíta raz a ukladá do cache (fotka sa nemení),
4. nájde rybu na novej fotke, vyreže ju a porovná s galériou,
5. vráti kandidátov s istotou alebo „nová ryba“.

Učenie: každý potvrdený úlovok je hneď súčasťou galérie (je to riadok
v `catches`), takže mozog ho pozná od ďalšieho dopytu.

Nepotrebuje tajné kľúče: SUPABASE_URL a publishable kľúč sú verejné.

  SUPABASE_URL=... SUPABASE_KEY=sb_publishable_... \
  uvicorn service.app:app --host 0.0.0.0 --port 8080
"""

from __future__ import annotations

import logging
import os
import tempfile
import threading
import time
from pathlib import Path

import cv2
import httpx
import numpy as np
from fastapi import FastAPI, File, Form, Header, HTTPException, UploadFile
from pydantic import BaseModel

from supina_brain import __version__
from supina_brain import features as F
from supina_brain.brain import Brain, Record

SUPABASE_URL = os.environ.get("SUPABASE_URL",
                              "https://pspcrmvqmspfzxfzqrtd.supabase.co")
SUPABASE_KEY = os.environ.get("SUPABASE_KEY",
                              "sb_publishable_yUo7zs1AZF9zeedNZFBdDQ_K_9MGOjW")
PHOTO_BUCKET = "catch-photos"
CACHE = Path(os.environ.get("BRAIN_CACHE", "/data/prints"))
# Kalibrácia (docs/mozog-architektura.md): cudzie ryby majú do ~8 bodov,
# tá istá ryba 20+. Prah 15 = 50 % istota, 40 bodov ≈ 95 %.
THRESHOLD = float(os.environ.get("BRAIN_THRESHOLD", "15"))
SLOPE = float(os.environ.get("BRAIN_SLOPE", "0.12"))
MAX_UPLOAD = 15 * 1024 * 1024
MODEL = f"supina-brain-{__version__}"

log = logging.getLogger("supina-brain")
app = FastAPI(title="Šupina Brain", version=__version__)
_lock = threading.Lock()  # modely bežia po jednom (CPU)


class Candidate(BaseModel):
    fish_id: str
    score: int
    confidence: float
    catch_id: str


class IdentifyResult(BaseModel):
    is_new: bool
    candidates: list[Candidate]
    model: str
    gallery: int
    took_ms: int


def _headers(token: str) -> dict[str, str]:
    return {"apikey": SUPABASE_KEY, "Authorization": f"Bearer {token}"}


def _token(authorization: str | None) -> str:
    if not authorization or not authorization.lower().startswith("bearer "):
        raise HTTPException(401, "Chýba prihlásenie.")
    token = authorization.split(" ", 1)[1].strip()
    r = httpx.get(f"{SUPABASE_URL}/auth/v1/user", headers=_headers(token),
                  timeout=10)
    if r.status_code != 200:
        raise HTTPException(401, "Neplatné prihlásenie.")
    return token


def _gallery(token: str, water_id: str, species: str, side: str) -> list[dict]:
    r = httpx.get(
        f"{SUPABASE_URL}/rest/v1/catches",
        params={
            "select": "id,fish_id,photo_path,side,fish!inner(water_id,species)",
            "fish.water_id": f"eq.{water_id}",
            "fish.species": f"eq.{species}",
            "side": f"eq.{side}",
            "photo_path": "not.is.null",
        },
        headers=_headers(token), timeout=20)
    if r.status_code != 200:
        raise HTTPException(502, "Nepodarilo sa načítať galériu revíru.")
    return r.json()


def _cache_file(catch_id: str) -> Path:
    return CACHE / f"{catch_id}.npz"


def _prints_for(row: dict) -> F.Features | None:
    """Odtlačok fotky úlovku z galérie (z cache, inak stiahne a spočíta)."""
    cf = _cache_file(row["id"])
    if cf.exists():
        z = np.load(cf)
        return F.Features(z["xy"], z["des"]) if len(z["xy"]) else None
    url = (f"{SUPABASE_URL}/storage/v1/object/public/{PHOTO_BUCKET}/"
           f"{row['photo_path']}")
    r = httpx.get(url, timeout=30)
    if r.status_code != 200:
        return None
    with tempfile.NamedTemporaryFile(suffix=".jpg") as tmp:
        tmp.write(r.content)
        tmp.flush()
        try:
            f = F.from_photo(tmp.name, head_right=row["side"] == "right")[0]
        except Exception as e:  # noqa: BLE001 – fotka bez ryby a pod.
            log.warning("galéria %s: %s", row["id"], e)
            f = F.Features(np.zeros((0, 2), np.float32),
                           np.zeros((0, 128), np.float32))
    CACHE.mkdir(parents=True, exist_ok=True)
    np.savez(cf, xy=f.xy, des=f.des)
    return f if len(f) else None


@app.get("/health")
def health() -> dict:
    return {"ok": True, "model": MODEL}


@app.post("/identify", response_model=IdentifyResult)
def identify(
    photo: UploadFile = File(...),
    water_id: str = Form(...),
    species: str = Form(...),
    side: str = Form(..., pattern="^(left|right)$"),
    authorization: str | None = Header(None),
) -> IdentifyResult:
    t0 = time.time()
    token = _token(authorization)
    data = photo.file.read(MAX_UPLOAD + 1)
    if len(data) > MAX_UPLOAD:
        raise HTTPException(413, "Fotka je príliš veľká.")
    img = cv2.imdecode(np.frombuffer(data, np.uint8), cv2.IMREAD_COLOR)
    if img is None:
        raise HTTPException(400, "Neviem prečítať fotku.")
    rows = _gallery(token, water_id, species, side)

    with _lock:
        with tempfile.NamedTemporaryFile(suffix=".jpg") as tmp:
            cv2.imwrite(tmp.name, img)
            try:
                query = F.from_photo(tmp.name, head_right=side == "right")
            except Exception as e:  # noqa: BLE001
                log.warning("identify: %r", e)
                raise HTTPException(
                    422, "Na fotke som nenašiel rybu. Odfoť celý bok ryby "
                         "v rámčeku.") from e
        brain = Brain(threshold=THRESHOLD, slope=SLOPE)
        catch_of: dict[str, str] = {}
        for row in rows:
            f = _prints_for(row)
            if f is not None:
                brain.records.append(Record(row["fish_id"], row["id"], f))
        d = brain.identify(query, top=3)
        for c in d.candidates:
            catch_of[c.fish_id] = c.photo_id

    return IdentifyResult(
        is_new=d.is_new,
        candidates=[Candidate(fish_id=c.fish_id, score=c.score,
                              confidence=round(c.confidence, 3),
                              catch_id=catch_of[c.fish_id])
                    for c in d.candidates if c.score > 0],
        model=MODEL,
        gallery=len(brain.records),
        took_ms=int((time.time() - t0) * 1000),
    )


class EnrollRequest(BaseModel):
    catch_id: str


@app.post("/enroll")
def enroll(req: EnrollRequest, authorization: str | None = Header(None)) -> dict:
    """Predpočíta odtlačok nového úlovku, aby bolo ďalšie hľadanie rýchle."""
    token = _token(authorization)
    r = httpx.get(f"{SUPABASE_URL}/rest/v1/catches",
                  params={"select": "id,fish_id,photo_path,side",
                          "id": f"eq.{req.catch_id}"},
                  headers=_headers(token), timeout=10)
    rows = r.json() if r.status_code == 200 else []
    if not rows or not rows[0].get("photo_path"):
        raise HTTPException(404, "Úlovok s fotkou neexistuje.")
    with _lock:
        f = _prints_for(rows[0])
    return {"ok": True, "points": len(f) if f else 0}
