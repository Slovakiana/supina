"""Príjem úlovkov: fotka z inboxu → výrez ryby, kontrola, odtlačky.

Mozog začína s prázdnou pamäťou. Prvú rybu si len zapamätá; ďalšie
porovná pri nočnom rozmýšľaní (think.py).
"""

from __future__ import annotations

import hashlib
import json
from pathlib import Path

import cv2
import numpy as np
from PIL import Image, ImageOps

from supina_brain import features as FE
from supina_brain import quality

from . import neural
from .store import Home, now, pack, vec_bytes

PHOTO_EXT = {".jpg", ".jpeg", ".png", ".webp"}
MAX_BYTES = 40 * 1024 * 1024
MIN_POINTS = 40  # menej bodov šupín = fotka je rozmazaná alebo ryba malá
CROP_MAX_W = 1400


def read_photo(path: Path) -> tuple[np.ndarray, str | None]:
    """Fotka → BGR s otočením podľa EXIF a čas odfotenia (ak je)."""
    with Image.open(path) as im:
        taken = None
        try:
            exif = im.getexif()
            raw = exif.get_ifd(0x8769).get(36867) or exif.get(306)
            if raw:
                taken = str(raw).replace(":", "-", 2)
        except Exception:  # noqa: BLE001 – EXIF je nepovinný
            pass
        im = ImageOps.exif_transpose(im).convert("RGB")
        if im.width * im.height > 60_000_000:
            raise ValueError("Fotka je príliš veľká.")
        bgr = cv2.cvtColor(np.asarray(im), cv2.COLOR_RGB2BGR)
    return bgr, taken


def pending(home: Home) -> list[Path]:
    files = [p for p in home.inbox.rglob("*")
             if p.is_file() and p.suffix.lower() in PHOTO_EXT]
    return sorted(files)


def flank_variants(crop: np.ndarray, mask: np.ndarray, uncertain: bool):
    """Pripravený bok (šedý, CLAHE) pre odtlačky; pri neistom smere aj zrkadlo."""
    out = [FE.prepare(crop, mask)]
    if uncertain:
        out.append(FE.prepare(cv2.flip(crop, 1), cv2.flip(mask, 1)))
    return out


def ingest_file(home: Home, path: Path, model=None, model_sha: str | None = None) -> dict:
    raw = path.read_bytes()
    sha = hashlib.sha256(raw).hexdigest()
    with home.db() as c:
        if c.execute("SELECT 1 FROM catches WHERE sha=?", (sha,)).fetchone():
            return {"file": str(path), "status": "duplicate"}
    rec = {"sha": sha, "source": str(path), "added": now(), "taken": None,
           "status": "rejected", "reason": None, "side": None, "uncertain": 0,
           "quality": None, "points": 0, "crop": None}
    prints: list = []
    try:
        if len(raw) > MAX_BYTES:
            raise ValueError("Fotka je príliš veľká.")
        bgr, rec["taken"] = read_photo(path)
        from supina_brain import segment
        cut = segment.cut(bgr, None)
        q = quality.assess(cut.image, cut.mask)
        rec["quality"] = json.dumps({k: round(v, 3) if isinstance(v, float) else v
                                     for k, v in q.items()})
        rec["side"] = "left" if cut.flipped else "right"
        rec["uncertain"] = int(cut.uncertain)
        variants = flank_variants(cut.image, cut.mask, cut.uncertain)
        prints = [FE.extract(g, m) for g, m in variants]
        rec["points"] = len(prints[0])
        if rec["points"] < MIN_POINTS:
            raise ValueError(f"Málo detailov šupín ({rec['points']} bodov). "
                             "Fotka je asi rozmazaná alebo ryba príliš malá.")
        # Výrez: iba ryba, pozadie čierne (bez ľudí a okolia).
        crop = cut.image.copy()
        crop[cut.mask == 0] = 0
        s = min(1.0, CROP_MAX_W / crop.shape[1])
        if s < 1:
            size = (round(crop.shape[1] * s), round(crop.shape[0] * s))
            crop = cv2.resize(crop, size, interpolation=cv2.INTER_AREA)
            mask = cv2.resize(cut.mask, size, interpolation=cv2.INTER_NEAREST)
        else:
            mask = cut.mask
        name = f"{sha[:16]}.jpg"
        cv2.imwrite(str(home.crops / name), crop, [cv2.IMWRITE_JPEG_QUALITY, 92])
        cv2.imwrite(str(home.crops / f"{sha[:16]}-maska.png"), mask)
        rec["crop"] = name
        rec["status"] = "ok"
    except Exception as e:  # noqa: BLE001 – odmietnutá fotka nesmie zastaviť mozog
        rec["reason"] = str(e) or type(e).__name__
    with home.db() as c:
        if c.execute("SELECT 1 FROM catches WHERE sha=?", (sha,)).fetchone():
            # tú istú fotku medzitým prijal iný beh (napr. panel aj mozog naraz)
            return {"file": str(path), "status": "duplicate"}
        cur = c.execute(
            "INSERT INTO catches(sha,source,added,taken,status,reason,side,uncertain,"
            "quality,points,crop) VALUES(:sha,:source,:added,:taken,:status,:reason,"
            ":side,:uncertain,:quality,:points,:crop)", rec)
        cid = cur.lastrowid
        for v, f in enumerate(prints if rec["status"] == "ok" else []):
            c.execute("INSERT INTO prints VALUES(?,?,?)", (cid, v, pack(xy=f.xy, des=f.des)))
    if rec["status"] == "ok" and model is not None:
        embed_catch(home, cid, model, model_sha)
    if rec["status"] == "ok":
        try:
            deep_catch(home, cid)
        except Exception as e:  # noqa: BLE001 – druhé oči sú doplnok, nesmú zastaviť príjem
            home.log("DRUHE_OCI_CHYBA", catch=cid, reason=str(e))
    home.log("PRIJATY" if rec["status"] == "ok" else "ODMIETNUTY",
             catch=cid, file=path.name, side=rec["side"], points=rec["points"],
             reason=rec["reason"])
    return {"file": str(path), "status": rec["status"], "catch": cid,
            "reason": rec["reason"], "side": rec["side"], "points": rec["points"]}


def load_crop(home: Home, catch: dict) -> tuple[np.ndarray, np.ndarray]:
    stem = catch["crop"][:-4]
    img = cv2.imread(str(home.crops / catch["crop"]), cv2.IMREAD_COLOR)
    mask = cv2.imread(str(home.crops / f"{stem}-maska.png"), cv2.IMREAD_GRAYSCALE)
    if img is None or mask is None:
        raise FileNotFoundError(f"Chýba výrez úlovku {catch['id']}")
    return img, mask


def catch_tiles(home: Home, catch: dict) -> list[np.ndarray]:
    """Dlaždice boku pre každú variantu (pri neistom smere aj zrkadlo)."""
    img, mask = load_crop(home, catch)
    return [neural.tiles(g) for g, _ in flank_variants(img, mask, bool(catch["uncertain"]))]


def embed_catch(home: Home, cid: int, model, model_sha: str) -> None:
    catch = home.catch(cid)
    stacks = catch_tiles(home, catch)
    with home.db() as c:
        for v, t in enumerate(stacks):
            c.execute("INSERT OR REPLACE INTO embeddings VALUES(?,?,?,?)",
                      (cid, model_sha, v, vec_bytes(neural.embed(model, t))))


def deep_catch(home: Home, cid: int) -> bool:
    """Body druhých očí (ALIKED) pre úlovok; ak nie sú nainštalované, nič."""
    from . import deep
    if not deep.ready():
        return False
    catch = home.catch(cid)
    img, mask = load_crop(home, catch)
    variants = [(img, mask)]
    if catch["uncertain"]:
        variants.append((cv2.flip(img, 1), cv2.flip(mask, 1)))
    eyes = deep.eyes()
    with home.db() as c:
        for v, (im, m) in enumerate(variants):
            c.execute("INSERT OR REPLACE INTO deep_prints VALUES(?,?,?)",
                      (cid, v, deep.pack(eyes.features(im, m))))
    return True


def deep_missing(home: Home, progress=None) -> int:
    """Doplní body druhých očí starším úlovkom (raz, po inštalácii)."""
    from . import deep
    if not deep.ready():
        return 0
    with home.db() as c:
        ids = [r[0] for r in c.execute(
            "SELECT id FROM catches WHERE status='ok' AND id NOT IN (SELECT catch FROM deep_prints)")]
    for k, cid in enumerate(ids):
        home.activity("rozmyslanie", f"Druhé oči si prezerajú úlovok {cid}", k, len(ids), a=cid)
        try:
            deep_catch(home, cid)
        except Exception as e:  # noqa: BLE001 – jeden zlý výrez nesmie zastaviť rozmýšľanie
            # prázdny záznam: úlovok sa nebude skúšať stále dookola, druhé oči ho len vynechajú
            with home.db() as c:
                c.execute("INSERT OR REPLACE INTO deep_prints VALUES(?,?,?)",
                          (cid, 0, deep.pack({"kp": np.zeros((0, 2), np.float32),
                                              "des": np.zeros((0, 128), np.float32),
                                              "size": np.zeros(2, np.float32)})))
            home.log("DRUHE_OCI_CHYBA", catch=cid, reason=str(e) or type(e).__name__)
        if progress:
            progress(k + 1, len(ids))
    return len(ids)


def embed_missing(home: Home, model, model_sha: str) -> int:
    """Doplní neurónové odtlačky aktívnym modelom (napr. po schválení nového)."""
    with home.db() as c:
        ids = [r[0] for r in c.execute(
            "SELECT id FROM catches WHERE status='ok' AND id NOT IN "
            "(SELECT catch FROM embeddings WHERE model=?)", (model_sha,))]
    for cid in ids:
        embed_catch(home, cid, model, model_sha)
    return len(ids)


def ingest_inbox(home: Home, model=None, model_sha=None, limit: int | None = None) -> list[dict]:
    with home.db() as c:
        known = {r[0] for r in c.execute("SELECT source FROM catches")}
    out = []
    todo = [p for p in pending(home) if str(p) not in known][:limit]
    for k, p in enumerate(todo):
        home.activity("prijem", f"Pozerám sa na fotku {p.name}", k, len(todo), file=p.name)
        r = ingest_file(home, p, model, model_sha)
        out.append(r)
        if r.get("catch"):
            home.put("last_seen", r["catch"])
    if todo:
        home.idle()
    return out
