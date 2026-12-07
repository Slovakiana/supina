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
import hashlib
from urllib.parse import quote
import os
import tempfile
import threading
import time
from pathlib import Path
from contextlib import contextmanager

import cv2
from PIL import Image, UnidentifiedImageError
import io
import httpx
import numpy as np
from fastapi import FastAPI, File, Form, Header, HTTPException, UploadFile
from pydantic import BaseModel
from uuid import UUID
from service.memory_store import Memory, MemoryUnavailable
from service import neural as N
from service import dataset as D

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
THRESHOLD = float(os.environ.get("BRAIN_THRESHOLD", "25"))
SLOPE = float(os.environ.get("BRAIN_SLOPE", "0.12"))
MAX_UPLOAD = 15 * 1024 * 1024
MAX_GALLERY = 200
MAX_CANDIDATES = 5
MODEL = f"supina-brain-{__version__}"
NEURAL_MODEL = f"carp-neural-{N.DIGEST[:12]}"
# Kosínus, od ktorého neurónový signál sám pridá kandidáta (prah 0.65 z open-set
# experimentu na kontrolovaných dátach; v teréne nekalibrovaný).
NEURAL_FLOOR = float(os.environ.get("BRAIN_NEURAL_FLOOR", "0.65"))

log = logging.getLogger("supina-brain")
app = FastAPI(title="Šupina Brain", version=__version__)
_lock = threading.Lock()  # modely bežia po jednom (CPU)

@contextmanager
def _inference_slot():
    if not _lock.acquire(timeout=3):
        raise HTTPException(503, 'Brain busy; retry later', headers={'Retry-After':'5'})
    try:
        yield
    finally:
        _lock.release()


class Candidate(BaseModel):
    fish_id: str
    score: int
    confidence: float
    catch_id: str
    neural_similarity: float | None = None


class IdentifyResult(BaseModel):
    is_new: bool
    candidates: list[Candidate]
    model: str
    gallery: int
    took_ms: int
    gallery_requested: int = 0
    gallery_unusable: int = 0  # fotky galérie, na ktorých sa ryba nedá nájsť
    gallery_complete: bool = True


def _headers(token: str) -> dict[str, str]:
    return {"apikey": SUPABASE_KEY, "Authorization": f"Bearer {token}"}


def _session(authorization: str | None) -> tuple[str,str]:
    if not authorization or not authorization.lower().startswith("bearer "):
        raise HTTPException(401, "Chýba prihlásenie.")
    token = authorization.split(" ", 1)[1].strip()
    if not token:
        raise HTTPException(401, "Chýba prihlásenie.")
    try:
        r = httpx.get(f"{SUPABASE_URL}/auth/v1/user", headers=_headers(token), timeout=10)
    except httpx.RequestError as e:
        raise HTTPException(503, "Overenie prihlásenia je dočasne nedostupné.") from e
    if r.status_code in (401,403):
        raise HTTPException(401, "Neplatné prihlásenie.")
    if r.status_code != 200:
        raise HTTPException(503, "Overenie prihlásenia je dočasne nedostupné.")
    try:
        owner=str(UUID(r.json()["id"]))
    except (ValueError,KeyError,TypeError) as e:
        raise HTTPException(401,"Invalid user identity") from e
    return token,owner


def _token(authorization: str | None) -> str:
    return _session(authorization)[0]


def _gallery(token: str, water_id: str, species: str, side: str) -> list[dict]:
    r = httpx.get(
        f"{SUPABASE_URL}/rest/v1/catches",
        params={
            "select": "id,fish_id,photo_path,side,visibility,fish!inner(water_id,species)",
            "fish.water_id": f"eq.{water_id}",
            "fish.species": f"eq.{species}",
            "side": f"eq.{side}",
            "photo_path": "not.is.null",
            "order": "id.asc",
            "limit": MAX_GALLERY + 1,
        },
        headers=_headers(token), timeout=20)
    if r.status_code != 200:
        raise HTTPException(502, "Nepodarilo sa načítať galériu revíru.")
    rows = r.json()
    if not isinstance(rows, list):
        raise HTTPException(502, "Invalid gallery response")
    if len(rows) > MAX_GALLERY:
        raise HTTPException(503, "Gallery capacity exceeded; narrow the search")
    return rows


def _cache_file(catch_id: str, photo_path: str, side: str) -> Path:
    key = hashlib.sha256(f"{MODEL}|{catch_id}|{photo_path}|{side}".encode()).hexdigest()
    return CACHE / f"{key}.npz"


def _decode_photo(data):
    if len(data)>MAX_UPLOAD:raise HTTPException(413,'Photo too large')
    try:
        with Image.open(io.BytesIO(data)) as im:
            if im.width*im.height>25000000:raise HTTPException(413,'Maximum 25 MP')
            if im.format not in ('JPEG','PNG','WEBP'):raise HTTPException(400,'Unsupported photo format')
            im.verify()
    except (Image.DecompressionBombError,):
        raise HTTPException(413,'Maximum 25 MP')
    except (UnidentifiedImageError,OSError,ValueError,SyntaxError):
        raise HTTPException(400,'Invalid photo')
    img=cv2.imdecode(np.frombuffer(data,np.uint8),cv2.IMREAD_COLOR)
    if img is None:raise HTTPException(400,'Invalid photo')
    return img


def _analyze(img: np.ndarray, head_right: bool | None) -> tuple[list[F.Features], object]:
    """Vyreže rybu a spočíta odtlačok (ako F.from_photo, ale bez dočasného súboru)."""
    from supina_brain import segment
    c = segment.cut(img, head_right)
    out = [F.extract(*F.prepare(c.image, c.mask))]
    if c.uncertain:
        out.append(F.extract(*F.prepare(cv2.flip(c.image, 1), cv2.flip(c.mask, 1))))
    return out, c


def _emb_file(catch_id: str, photo_path: str, side: str) -> Path:
    cf = _cache_file(catch_id, photo_path, side)
    return cf.with_name(f"{cf.stem}.{N.DIGEST[:12]}.emb.npz")


def _load_emb(path: Path) -> dict[str, np.ndarray] | None:
    if not path.exists():
        return None
    try:
        with np.load(path, allow_pickle=False) as z:
            out = {k: z[k] for k in z.files if k in N.REGIONS}
        if all(v.shape == (256,) and v.dtype == np.float32 and np.isfinite(v).all() for v in out.values()):
            return out
    except (OSError, ValueError, KeyError):
        pass
    log.warning("Invalid cached embedding; recomputing")
    return None


def _save_npz(target: Path, **arrays) -> None:
    CACHE.mkdir(parents=True, exist_ok=True)
    fd, name = tempfile.mkstemp(dir=CACHE, suffix=".npz")
    os.close(fd)
    try:
        np.savez(name, **arrays)
        os.replace(name, target)
    finally:
        Path(name).unlink(missing_ok=True)


def _prints_for(row: dict, token: str) -> F.Features | None:
    return _gallery_entry(row, token, neural=False)[0]


# Stav fotky galérie: OK = porovnateľná; UNUSABLE = stiahnutá, ale ryba sa na nej
# nedá nájsť (výsledok sa pamätá, kým sa nezmení model alebo fotka);
# UNAVAILABLE = nepodarilo sa ju získať (sieť, zmazaná) – hľadanie je neúplné.
OK, UNUSABLE, UNAVAILABLE = "ok", "unusable", "unavailable"


def _unusable_file(catch_id: str, photo_path: str, side: str) -> Path:
    cf = _cache_file(catch_id, photo_path, side)
    return cf.with_name(f"{cf.stem}.unusable")


def _mark_unusable(path: Path, reason: str) -> None:
    try:
        CACHE.mkdir(parents=True, exist_ok=True)
        path.write_text(reason[:200], encoding="utf-8")
    except OSError:
        log.warning("Cannot record unusable gallery photo")


def _gallery_entry(row: dict, token: str, neural: bool) -> tuple[F.Features | None, dict]:
    f, emb, _ = _gallery_entry_status(row, token, neural)
    return f, emb


def _gallery_entry_status(row: dict, token: str, neural: bool) -> tuple[F.Features | None, dict, str]:
    """Odtlačok, neurónové vektory a stav fotky úlovku z galérie (z cache, inak stiahne a spočíta)."""
    cf = _cache_file(row["id"], row["photo_path"], row["side"])
    ef = _emb_file(row["id"], row["photo_path"], row["side"])
    uf = _unusable_file(row["id"], row["photo_path"], row["side"])
    # Galéria sú úlovky, ktoré rybárovi ukázala databáza (RLS na catches,
    # súkromné úlovky iných tam nie sú). Fotky v buckete sú verejné, ale
    # Storage dovolí cez /authenticated čítať iba vlastné súbory, takže by
    # mozog porovnával len s vlastnými úlovkami. Preto verejná adresa.
    url = (f"{SUPABASE_URL}/storage/v1/object/public/{PHOTO_BUCKET}/"
           + quote(row["photo_path"], safe="/"))
    if "visibility" in row and row["visibility"] != "public":
        D.forget(row["id"])  # súkromný úlovok do tréningovej sady nepatrí
    # Aj pri odtlačku z cache over, že fotka ešte existuje (zmazaný úlovok).
    try:
        with httpx.stream("GET", url, headers=_headers(token), timeout=30) as r:
            if r.status_code == 404:
                D.forget(row["id"])
            if r.status_code != 200:
                return None, {}, UNAVAILABLE
            if uf.exists():
                return None, {}, UNUSABLE
            cached = None
            if cf.exists():
                try:
                    with np.load(cf, allow_pickle=False) as z:
                        if (z["xy"].ndim==2 and z["xy"].shape[1]==2 and 8<=len(z["xy"])<=10000 and z["des"].shape==(len(z["xy"]),128) and np.isfinite(z["xy"]).all() and np.isfinite(z["des"]).all() and z["des"].dtype==np.float32 and z["xy"].dtype==np.float32):
                            cached = F.Features(z["xy"], z["des"])
                except (OSError, ValueError, KeyError):
                    log.warning("Invalid cached fingerprint; recomputing")
            emb = _load_emb(ef) if neural else {}
            if cached is not None and emb is not None and D.known(row):
                return cached, emb, OK
            data = bytearray()
            for block in r.iter_bytes():
                data.extend(block)
                if len(data) > MAX_UPLOAD:
                    _mark_unusable(uf, "too large")
                    return None, {}, UNUSABLE
    except httpx.RequestError:
        return None, {}, UNAVAILABLE
    data = bytes(data)
    try:
        img=_decode_photo(data)
    except HTTPException as e:
        _mark_unusable(uf, f"invalid photo: {e.detail}")
        return None, {}, UNUSABLE
    from supina_brain import segment
    emb = {}
    try:
        prints, cut = _analyze(img, row["side"] == "right")
        f = prints[0]
        if neural:
            emb = N.embed(cut.image, cut.mask)
            _save_npz(ef, **emb)
    except segment.NoFish as e:
        log.warning("galéria %s: %s (zapamätané, nepoužiteľná)", row["id"], e)
        _mark_unusable(uf, f"no fish: {e}")
        D.record(row, data, unusable_reason=f"no fish: {e}")
        return None, {}, UNUSABLE
    except Exception as e:  # noqa: BLE001 – neočakávaná chyba, skúsi sa znova
        log.warning("galéria %s: %r", row["id"], e)
        return None, {}, UNAVAILABLE
    if len(f)<8:
        _mark_unusable(uf, f"insufficient detail: {len(f)} points")
        D.record(row, data, unusable_reason=f"insufficient detail: {len(f)} points")
        return None, emb, UNUSABLE
    _save_npz(cf, xy=f.xy, des=f.des)
    D.record(row, data, cut, points=len(f), rois=list(emb) if neural else list(N.rois(cut.image, cut.mask)))
    return f, emb, OK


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
    img = _decode_photo(data)
    try:
        rows = _gallery(token, water_id, species, side)
    except httpx.RequestError as e:
        raise HTTPException(503, "Gallery temporarily unavailable") from e

    neural = N.is_carp(species) and N.status()["enabled"]
    with _inference_slot():
        try:
            query, cut = _analyze(img, side == "right")
        except Exception as e:  # noqa: BLE001
            log.warning("identify: %r", e)
            raise HTTPException(
                422, "Na fotke som nenašiel rybu. Odfoť celý bok ryby "
                     "v rámčeku.") from e
        if not any(len(f)>=8 for f in query):
            raise HTTPException(422, 'Insufficient biometric detail; recapture the fish flank')
        q_emb = N.embed(cut.image, cut.mask) if neural else {}
        brain = Brain(threshold=THRESHOLD, slope=SLOPE)
        catch_of: dict[str, str] = {}
        neural_best: dict[str, tuple[float, str]] = {}
        unusable = 0
        for row in rows:
            f, emb, state = _gallery_entry_status(row, token, neural=bool(q_emb))
            unusable += state == UNUSABLE
            if f is not None:
                brain.records.append(Record(row["fish_id"], row["id"], f))
            s = N.similarity(q_emb, emb) if q_emb else None
            if s is not None and s > neural_best.get(row["fish_id"], (-2.0, ""))[0]:
                neural_best[row["fish_id"]] = (s, row["id"])
        d = brain.identify(query, top=3)

    geo = {c.fish_id: c for c in d.candidates if c.score > 0}
    for c in geo.values():
        catch_of[c.fish_id] = c.photo_id
    strong = {fid: v for fid, v in neural_best.items() if v[0] >= NEURAL_FLOOR}
    for fid, (_, cid) in strong.items():
        catch_of.setdefault(fid, cid)
    # Poradie: spojenie poradí oboch signálov (reciprocal rank fusion), nie
    # zlúčené skóre – geometria a kosínus majú rôzne, nekalibrované stupnice.
    geo_rank = {fid: i for i, fid in enumerate(sorted(geo, key=lambda k: -geo[k].score))}
    neu_rank = {fid: i for i, fid in enumerate(sorted(neural_best, key=lambda k: -neural_best[k][0]))}
    fused = sorted(set(geo) | set(strong), key=lambda k: -(
        (1 / (10 + geo_rank[k]) if k in geo_rank else 0) +
        (1 / (10 + neu_rank[k]) if k in neu_rank else 0)))[:MAX_CANDIDATES]

    return IdentifyResult(
        is_new=d.is_new and not strong,
        candidates=[Candidate(fish_id=fid, score=geo[fid].score if fid in geo else 0,
                              confidence=round(geo[fid].confidence, 3) if fid in geo else 0.0,
                              catch_id=catch_of[fid],
                              neural_similarity=round(neural_best[fid][0], 4) if fid in neural_best else None)
                    for fid in fused],
        model=MODEL + ("+" + NEURAL_MODEL if q_emb else ""),
        gallery=len(brain.records),
        took_ms=int((time.time() - t0) * 1000),
        gallery_requested=len(rows),
        gallery_unusable=unusable,
        gallery_complete=len(brain.records)+unusable>=len(rows),
    )


class EnrollRequest(BaseModel):
    catch_id: str


@app.post("/enroll")
def enroll(req: EnrollRequest, authorization: str | None = Header(None)) -> dict:
    """Predpočíta odtlačok nového úlovku, aby bolo ďalšie hľadanie rýchle."""
    token = _token(authorization)
    r = httpx.get(f"{SUPABASE_URL}/rest/v1/catches",
                  params={"select": "id,fish_id,photo_path,side,visibility,fish(water_id,species)",
                          "id": f"eq.{req.catch_id}"},
                  headers=_headers(token), timeout=10)
    if r.status_code != 200:
        raise HTTPException(503,"Catch lookup unavailable")
    rows = r.json()
    if not rows or not rows[0].get("photo_path"):
        raise HTTPException(404, "Úlovok s fotkou neexistuje.")
    with _inference_slot():
        f = _prints_for(rows[0], token)
    return {"ok": bool(f is not None and len(f)>=8), "points": len(f) if f is not None else 0}


# Staging read endpoints; disabled unless explicitly enabled by deployment.
def _memory(authorization):
    if os.environ.get("BRAIN_MEMORY_ENABLED")!="1":
        raise HTTPException(503,"Persistent memory not enabled")
    _,owner=_session(authorization)
    try:
        return Memory(),owner
    except MemoryUnavailable as e:
        raise HTTPException(503,"Persistent memory unavailable") from e

@app.get("/v1/memory/identities")
def memory_identities(limit:int=100,offset:int=0,authorization:str|None=Header(None)):
    store,owner=_memory(authorization)
    try:
        return {"items":store.identities(owner,limit,offset)}
    except MemoryUnavailable as e:
        raise HTTPException(503,"Persistent memory unavailable") from e

@app.get("/v1/memory/identities/{identity}/observations")
def memory_observations(identity:UUID,limit:int=100,offset:int=0,authorization:str|None=Header(None)):
    store,owner=_memory(authorization)
    try:
        return {"items":store.observations(owner,identity,limit,offset)}
    except MemoryUnavailable as e:
        raise HTTPException(503,"Persistent memory unavailable") from e


class ConfirmObservation(BaseModel):
    identity_id: UUID | None = None

@app.post("/v1/memory/observations/{observation}/confirm")
def memory_confirm(observation:UUID,body:ConfirmObservation,authorization:str|None=Header(None)):
    if os.environ.get("BRAIN_MEMORY_WRITES_ENABLED")!="1":
        raise HTTPException(503,"Memory writes not enabled")
    store,owner=_memory(authorization)
    try:
        return {"identity_id":store.confirm(owner,observation,body.identity_id)}
    except MemoryUnavailable as e:
        raise HTTPException(409,"Observation cannot be confirmed") from e


def _identification_enabled() -> bool:
    """Rozpoznávanie je zapnuté, ak je nastavený backend a nevypol ho
    prevádzkovateľ (BRAIN_IDENTIFY_ENABLED=0)."""
    return (os.environ.get("BRAIN_IDENTIFY_ENABLED", "1") == "1"
            and SUPABASE_URL.startswith("https://") and bool(SUPABASE_KEY))


# Versioned conservative integration endpoint; legacy contract stays intact.
@app.get("/v2/capabilities")
def capabilities():
    return {"api_version":2,"model":MODEL,"decision_policy":"manual_review_only",
            "max_upload_bytes":MAX_UPLOAD,"max_pixels":25000000,"max_gallery":MAX_GALLERY,
            "sides":["left","right"],"automatic_identity_write":False,
            "identification_enabled":_identification_enabled(),
            "neural_enabled":N.status()["enabled"],
            "training_collection":D.enabled(),
            "memory_enabled":os.environ.get("BRAIN_MEMORY_ENABLED")=="1",
            "memory_writes_enabled":os.environ.get("BRAIN_MEMORY_ENABLED")=="1" and os.environ.get("BRAIN_MEMORY_WRITES_ENABLED")=="1"}

@app.post("/v2/identify")
def identify_v2(photo:UploadFile=File(...),water_id:UUID=Form(...),
                species:str=Form(...,min_length=1,max_length=80),
                side:str=Form(...,pattern="^(left|right)$"),
                authorization:str|None=Header(None)):
    # The existing gallery and segmentation path is used until Brain2 is field validated.
    result=identify(photo,str(water_id),species,side,authorization)
    candidates=[{"fish_id":c.fish_id,"catch_id":c.catch_id,"geometric_score":c.score,
                 "neural_similarity":c.neural_similarity}
                for c in result.candidates]
    return {"api_version":2,"model":result.model,"status":"incomplete_gallery" if not result.gallery_complete else "manual_review" if candidates else "insufficient_evidence",
            "candidates":candidates,"gallery":result.gallery,"gallery_requested":result.gallery_requested,
            "gallery_unusable":result.gallery_unusable,
            "gallery_complete":result.gallery_complete,"took_ms":result.took_ms,
            "automatic_identity_write":False,"calibrated_probability":False}


@app.get("/ready")
def readiness():
    """Local readiness only; no live auth calls or automatic model downloads."""
    from fastapi.responses import JSONResponse
    from supina_brain import segment
    loaded=all(k in segment._models for k in ("dp","dm","sp","sm"))
    cache_ok=False
    try:
        CACHE.mkdir(parents=True,exist_ok=True)
        with tempfile.NamedTemporaryFile(dir=CACHE) as f:f.write(b"ready");f.flush()
        cache_ok=True
    except OSError:pass
    configured=bool(os.environ.get("SUPABASE_URL") and os.environ.get("SUPABASE_KEY"))
    ok=loaded and cache_ok and configured
    return JSONResponse(status_code=200 if ok else 503,content={"ready":ok,"models_loaded":loaded,"cache_writable":cache_ok,"backend_configured":configured,"live_backend_verified":False})

@app.on_event("startup")
def warmup_if_enabled():
    if os.environ.get("BRAIN_WARMUP")=="1":
        from supina_brain.segment import _load
        with _lock:_load()
        log.info("neural: %s", N.status())
