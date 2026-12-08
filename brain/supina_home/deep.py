"""Druhé oči mozgu: naučené body šupín (ALIKED) a ich párovanie (LightGlue).

Prvé oči (RootSIFT) sú ručne navrhnutá matematika z roku 2004. Na zlých
fotkách (malé rozlíšenie, nočný blesk, ryba o rok väčšia) nájdu málo bodov.
Druhé oči sú hotové siete na hľadanie a párovanie bodov, natrénované na
miliónoch fotiek (ALIKED: BSD-3, LightGlue: Apache 2.0). Rybu nepoznajú
a nič nerozhodujú – len ukážu, ktoré body na dvoch bokoch k sebe patria.

Rozhoduje stále náš mozog:
- naše geometrické overenie (body musia sedieť v rovnakom usporiadaní,
  povolené natočenie, priblíženie a rast do výšky, nie ľubovoľná deformácia),
- naše prahy nastavené na našej skúšobnej sade (tie isté vs. cudzie ryby),
- a človek, ktorý pár potvrdí.

Ak druhé oči nie sú nainštalované, mozog funguje ako doteraz.
"""

from __future__ import annotations

import hashlib
import io
import threading
from pathlib import Path

import cv2
import numpy as np

WIDTH = 640           # šírka výrezu pre druhé oči
MAX_POINTS = 1024
MIN_CONFIDENCE = 0.2  # LightGlue: istota jednej dvojice bodov
VERSION = 1           # zmena spôsobu = prepočet skóre párov

# Váhy sa sťahujú raz a overujú odtlačkom SHA-256 (nikdy nespúšťame cudzí kód).
WEIGHTS = {
    "aliked-n16.pth": ("https://huggingface.co/kornia/aliked/resolve/main/aliked-n16.pth",
                       "5be8704840ed662d9d8c561bf7279c222092674e7eb05fd0feab94899e9d82f2"),
    "aliked_lightglue_v0-1_arxiv.pth": (
        "https://github.com/cvg/LightGlue/releases/download/v0.1_arxiv/aliked_lightglue.pth",
        "d975e965b105311a6143194852297dff4f02aea5cc2e10cecfed966ca0e22503"),
}

_lock = threading.Lock()
_eyes = None


def installed() -> bool:
    try:
        import lightglue  # noqa: F401
    except ImportError:
        return False
    return True


def _ckpt_dir() -> Path:
    import torch
    return Path(torch.hub.get_dir()) / "checkpoints"


def ensure_weights(progress=print) -> None:
    """Stiahne a overí váhy do medzipamäte PyTorch (raz)."""
    import urllib.request
    d = _ckpt_dir()
    d.mkdir(parents=True, exist_ok=True)
    for name, (url, sha) in WEIGHTS.items():
        f = d / name
        if f.exists() and hashlib.sha256(f.read_bytes()).hexdigest() == sha:
            continue
        progress(f"Sťahujem váhy druhých očí: {name}")
        part = f.with_suffix(".part")
        with urllib.request.urlopen(url, timeout=120) as r, open(part, "wb") as out:
            out.write(r.read())
        got = hashlib.sha256(part.read_bytes()).hexdigest()
        if got != sha:
            part.unlink(missing_ok=True)
            raise ValueError(f"Váhy {name} nesedia s odtlačkom, nepoužijem ich.")
        part.replace(f)


def ready() -> bool:
    if not installed():
        return False
    d = _ckpt_dir()
    return all((d / n).exists() for n in WEIGHTS)


class Eyes:
    def __init__(self, device: str | None = None):
        import torch
        from lightglue import ALIKED, LightGlue
        ensure_weights()
        self.torch = torch
        self.dev = device or ("cuda" if torch.cuda.is_available() else "cpu")
        self.extractor = ALIKED(max_num_keypoints=MAX_POINTS, detection_threshold=0.0005).eval().to(self.dev)
        self.matcher = LightGlue(features="aliked", depth_confidence=-1,
                                 width_confidence=-1).eval().to(self.dev)

    def features(self, img: np.ndarray, mask: np.ndarray | None) -> dict[str, np.ndarray]:
        """Výrez ryby (BGR, čierne pozadie) + maska → body a popisy len na rybe."""
        torch = self.torch
        h, w = img.shape[:2]
        s = WIDTH / w
        img = cv2.resize(img, (WIDTH, max(1, round(h * s))),
                         interpolation=cv2.INTER_AREA if s < 1 else cv2.INTER_CUBIC)
        if img.ndim == 2:
            img = cv2.cvtColor(img, cv2.COLOR_GRAY2BGR)
        t = torch.from_numpy(cv2.cvtColor(img, cv2.COLOR_BGR2RGB)).permute(2, 0, 1).float() / 255
        with torch.inference_mode():
            f = self.extractor.extract(t.to(self.dev))
        kp = f["keypoints"][0].cpu().numpy().astype(np.float32)
        de = f["descriptors"][0].cpu().numpy().astype(np.float32)
        if mask is not None:
            m = cv2.resize(mask, (img.shape[1], img.shape[0]), interpolation=cv2.INTER_NEAREST)
            # odstup od obrysu, aby sa nepárovali hrany ryby s pozadím
            m = cv2.erode((m > 127).astype(np.uint8), np.ones((15, 15), np.uint8))
            xy = np.clip(kp.round().astype(int), 0, [m.shape[1] - 1, m.shape[0] - 1])
            keep = m[xy[:, 1], xy[:, 0]] > 0
            kp, de = kp[keep], de[keep]
        return {"kp": kp, "des": de, "size": np.array([img.shape[1], img.shape[0]], np.float32)}

    def match(self, a: dict, b: dict) -> tuple[np.ndarray, np.ndarray]:
        torch = self.torch
        if len(a["kp"]) < 8 or len(b["kp"]) < 8:
            z = np.zeros((0, 2), np.float32)
            return z, z

        def d(x):
            return {"keypoints": torch.from_numpy(x["kp"])[None].to(self.dev),
                    "descriptors": torch.from_numpy(x["des"])[None].to(self.dev),
                    "image_size": torch.from_numpy(x["size"])[None].to(self.dev)}
        with torch.inference_mode():
            r = self.matcher({"image0": d(a), "image1": d(b)})
        m = r["matches"][0].cpu().numpy()
        sc = r["scores"][0].cpu().numpy()
        m = m[sc > MIN_CONFIDENCE]
        return a["kp"][m[:, 0]], b["kp"][m[:, 1]]


def eyes() -> Eyes:
    global _eyes
    with _lock:
        if _eyes is None:
            _eyes = Eyes()
        return _eyes


def verified(src: np.ndarray, dst: np.ndarray) -> int:
    return int(inlier_mask(src, dst).sum())


def inlier_mask(src: np.ndarray, dst: np.ndarray) -> np.ndarray:
    """Naše overenie: koľko dvojíc bodov sedí na jednu rozumnú premenu tela.

    Povolené: natočenie do 25°, priblíženie 0,6–1,7× a rast do výšky
    (pomer osí do 1,5 – ryba za rok zhrubne viac, než sa predĺži).
    Mimo toho je to náhoda, nie tá istá ryba.
    """
    none = np.zeros(len(src), bool)
    if len(src) < 8:
        return none
    M, mask = cv2.estimateAffine2D(src, dst, method=cv2.RANSAC, ransacReprojThreshold=8.0,
                                   maxIters=4000, confidence=0.999, refineIters=10)
    if M is None or mask is None:
        return none
    sv = np.linalg.svd(M[:, :2], compute_uv=False)
    rot = abs(float(np.degrees(np.arctan2(M[1, 0], M[0, 0]))))
    if sv.min() < 0.6 or sv.max() > 1.7 or sv.max() / sv.min() > 1.5 or rot > 25 \
            or np.linalg.det(M[:, :2]) <= 0:
        return none
    return mask.ravel().astype(bool)


def best_match(pa: list[dict], pb: list[dict]):
    """Najlepšia dvojica variantov: (počet, body A, body B, variant A, variant B)."""
    best = (0, np.zeros((0, 2)), np.zeros((0, 2)), 0, 0)
    for va, a in enumerate(pa):
        for vb, b in enumerate(pb):
            src, dst = eyes().match(a, b)
            k = inlier_mask(src, dst)
            if k.sum() > best[0]:
                best = (int(k.sum()), src[k], dst[k], va, vb)
    return best


def score(a: dict, b: dict) -> int:
    src, dst = eyes().match(a, b)
    return verified(src, dst)


def pack(f: dict) -> bytes:
    buf = io.BytesIO()
    np.savez(buf, kp=f["kp"], des=f["des"].astype(np.float16), size=f["size"])
    return buf.getvalue()


def unpack(blob: bytes) -> dict:
    with np.load(io.BytesIO(blob), allow_pickle=False) as z:
        return {"kp": z["kp"], "des": z["des"].astype(np.float32), "size": z["size"]}
