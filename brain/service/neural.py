"""Kaprí neurónový encoder pre službu mozgu (druhý signál vedľa geometrie).

Encoder z výskumu (brain/lab/train_carp_neural.py, beh 47842625445) mapuje
anatomický výrez boku kapra (ROI1, ROI2) na 256-rozmerný normalizovaný vektor.
Podobnosť dvoch výrezov je kosínus vektorov. Nie je to pravdepodobnosť
totožnosti a v teréne nie je kalibrovaná; slúži iba na poradie kandidátov.

Zapne sa, keď existuje súbor váh (BRAIN_ENCODER, predvolene
C:/Supina/models/carp-v1/weights.safetensors) so správnym SHA-256. Bez neho
služba beží ako predtým, iba s geometriou.
"""
from __future__ import annotations

import hashlib
import logging
import os
import sys
import threading
from pathlib import Path

import cv2
import numpy as np

DIGEST = "790eb7e2ed3d801c88639fe37078d3588cf9e635d5289b7ea441efe84cfdfdc5"
DEFAULT_WEIGHTS = Path(os.environ.get("SUPINA_HOME", r"C:\Supina")) / "models" / "carp-v1" / "weights.safetensors"
# Anatomické výrezy podľa Bartunek & Cisar (2022), hlava vľavo.
REGIONS = {"ROI1": (.30, .18, .58, .52), "ROI2": (.27, .23, .60, .62)}
SIZE = (160, 128)  # šírka, výška vstupu encodera
MIN_ROI = (64, 80)  # najmenší výrez (výška, šírka) v pixeloch pred zmenšením
MIN_MASK = .98      # podiel výrezu, ktorý musí byť ryba
CARP = ("Kapor", "Sazan")

log = logging.getLogger("supina-brain.neural")
_lock = threading.Lock()
_state: dict = {}


def is_carp(species: str) -> bool:
    return species.startswith(CARP[0]) or species == CARP[1]


def weights_path() -> Path:
    return Path(os.environ.get("BRAIN_ENCODER", str(DEFAULT_WEIGHTS)))


def _model():
    """Načíta encoder raz. Vráti (model, device) alebo None, ak nie je dostupný."""
    with _lock:
        if "model" in _state:
            return _state["model"]
        _state["model"] = None
        if os.environ.get("BRAIN_NEURAL_ENABLED", "1") != "1":
            _state["reason"] = "disabled"
            return None
        path = weights_path()
        try:
            raw = path.read_bytes()
        except OSError:
            _state["reason"] = f"weights not found: {path}"
            log.warning("neural encoder off: %s", _state["reason"])
            return None
        if hashlib.sha256(raw).hexdigest() != DIGEST:
            _state["reason"] = "weights SHA-256 mismatch"
            log.error("neural encoder off: %s", _state["reason"])
            return None
        import torch
        from safetensors.torch import load
        lab = Path(__file__).resolve().parents[1] / "lab"
        if str(lab) not in sys.path:
            sys.path.insert(0, str(lab))
        from train_carp_neural import CarpEncoder
        device = "cuda" if torch.cuda.is_available() else "cpu"
        model = CarpEncoder()
        model.load_state_dict(load(raw), strict=True)
        model.to(device).eval()
        with torch.inference_mode():
            test = model(torch.zeros((1, 1, SIZE[1], SIZE[0]), device=device))
        if tuple(test.shape) != (1, 256) or not torch.isfinite(test).all():
            _state["reason"] = "encoder self-test failed"
            return None
        _state["model"] = (model, device)
        _state["device"] = torch.cuda.get_device_name(0) if device == "cuda" else "cpu"
        _state["reason"] = "ok"
        log.info("neural encoder on %s", _state["device"])
        return _state["model"]


def status() -> dict:
    _model()
    return {"enabled": _state.get("model") is not None, "device": _state.get("device"),
            "reason": _state.get("reason"), "weights_sha256": DIGEST}


def rois(image: np.ndarray, mask: np.ndarray) -> dict[str, np.ndarray]:
    """Šedé výrezy ROI1/ROI2 z vyrezanej ryby s hlavou vpravo (segment.FishCut)."""
    img = cv2.flip(image, 1)
    mk = cv2.flip(mask, 1) > 0
    h, w = mk.shape
    out = {}
    for region, (x0, y0, x1, y1) in REGIONS.items():
        a, b = round(w * x0), round(w * x1)
        c, d = round(h * y0), round(h * y1)
        roi = img[c:d, a:b].copy()
        m = mk[c:d, a:b]
        if roi.shape[0] < MIN_ROI[0] or roi.shape[1] < MIN_ROI[1] or m.mean() < MIN_MASK:
            continue
        roi[~m] = 0
        gray = cv2.cvtColor(roi, cv2.COLOR_BGR2GRAY) if roi.ndim == 3 else roi
        sample = cv2.resize(gray, SIZE, interpolation=cv2.INTER_AREA)
        if cv2.Laplacian(sample, cv2.CV_64F).var() < 20:
            continue
        if (gray[m] >= 250).mean() > .10:
            continue
        out[region] = sample
    return out


def embed(image: np.ndarray, mask: np.ndarray) -> dict[str, np.ndarray]:
    """Vektory pre dostupné výrezy; prázdny slovník, ak encoder nebeží."""
    loaded = _model()
    if loaded is None:
        return {}
    crops = rois(image, mask)
    if not crops:
        return {}
    import torch
    model, device = loaded
    names = sorted(crops)
    x = torch.from_numpy(np.stack([crops[n] for n in names])).float()[:, None].to(device) / 255
    with torch.inference_mode():
        vec = model(x).cpu().numpy().astype(np.float32)
    return {n: v for n, v in zip(names, vec) if v.shape == (256,) and np.isfinite(v).all()}


def similarity(a: dict[str, np.ndarray], b: dict[str, np.ndarray]) -> float | None:
    """Priemerný kosínus cez spoločné výrezy, alebo None bez spoločného výrezu."""
    common = sorted(set(a) & set(b))
    if not common:
        return None
    return float(np.mean([np.clip(a[r] @ b[r], -1, 1) for r in common]))
